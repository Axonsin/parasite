# Verify a pulled .rdc is a valid capture and report what is inside it.
#
# usage: python verify_rdc.py <file.rdc>
#        (omitted: the newest ../local/*.rdc is used)
#
# The renderdoc python module is located from RDPY_DIR, else ../local/rdpy, else the temp dir the
# earlier flow used. Copy the module (renderdoc.pyd + its dlls) into ../local/rdpy to make the repo
# self-contained; local/ is gitignored.
import sys, os, glob

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)


def find_pymodule():
    cands = [
        os.environ.get("RDPY_DIR"),
        os.path.join(REPO, "local", "rdpy"),
        os.path.join(os.environ.get("TEMP", r"C:\Windows\Temp"), "rdoc0", "rdpy"),
    ]
    for c in cands:
        if not c or not os.path.isdir(c):
            continue
        if any(os.path.exists(os.path.join(c, n)) for n in ("renderdoc.pyd", "renderdoc.so")):
            return c
    print("renderdoc python module not found; set RDPY_DIR to the directory holding renderdoc.pyd")
    print("tried:", [c for c in cands if c])
    sys.exit(3)


RDPY_DIR = find_pymodule()
sys.path.insert(0, RDPY_DIR)
if hasattr(os, "add_dll_directory"):
    os.add_dll_directory(RDPY_DIR)

import renderdoc as rd

if len(sys.argv) > 1:
    path = sys.argv[1]
    if not os.path.exists(path):
        print("no such file:", path)
        sys.exit(1)
else:
    cands = sorted(glob.glob(os.path.join(REPO, "local", "*.rdc")), key=os.path.getmtime)
    if not cands:
        print("no .rdc in ../local; pass a path")
        sys.exit(1)
    path = cands[-1]

print("file:", path, os.path.getsize(path), "bytes")

rd.InitialiseReplay(rd.GlobalEnvironment(), [])

cap = rd.OpenCaptureFile()
res = cap.OpenFile(path, "", None)
print("OpenFile:", res)
if res != rd.ResultCode.Succeeded:
    print("FAILED to open"); sys.exit(1)

print("driver:", cap.DriverName(), "| local replay support:", cap.LocalReplaySupport())

res2, sdf = cap.OpenCapture(rd.ReplayOptions(), None)
print("OpenCapture:", res2)
if res2 != rd.ResultCode.Succeeded:
    txt = str(res2)
    # A capture made on Adreno cannot be replayed on a desktop GPU that lacks the vendor extensions
    # (e.g. VK_QCOM_render_pass_shader_resolve). The file itself is fine - that is what is being
    # verified here - so report it as a distinct, non-failing outcome.
    if "unsupported or incompatible" in txt or "VK_QCOM" in txt:
        print("NOTE: file is valid and openable, but this host cannot replay it (captured on")
        print("      different hardware / missing vendor extension). Replay it on an Adreno machine")
        print("      or on the device itself.")
        print("VERIFY_FILE_OK_NO_LOCAL_REPLAY")
        sys.exit(0)
    print("FAILED to replay"); sys.exit(2)

# The introspection API differs between renderdoc python module versions (e.g. GetFrameNumber is
# absent on the older 1.4x module shipped for this workflow). Print what this module offers instead
# of dying after a successful OpenCapture - the open/replay result is the thing being verified.
def show(label, fn, *args):
    if not hasattr(sdf, fn):
        print("%s: (not available in this pymodule)" % label)
        return None
    try:
        return getattr(sdf, fn)(*args)
    except Exception as e:  # noqa: BLE001 - report, don't fail the verification
        print("%s: (error: %s)" % (label, e))
        return None


show("frame number", "GetFrameNumber")
rm = show("resource manager", "GetResourceManager")
if rm is not None:
    try:
        print("resources:", len(rm.GetResources()))
        print("textures:", len(rm.GetTextures()))
        print("buffers:", len(rm.GetBuffers()))
        print("pipelines:", len(rm.GetPipelines()))
    except Exception as e:  # noqa: BLE001
        print("resource counts: (error: %s)" % e)

acts = show("root actions", "GetRootActions")
if acts is not None:
    # count draws/dispatches over the action tree
    def walk(actions, depth=0, acc=None):
        if acc is None:
            acc = {"draw": 0, "dispatch": 0, "clear": 0, "other": 0, "total": 0}
        for a in actions:
            acc["total"] += 1
            fl = a.flags
            if fl & rd.ActionFlags.Drawcall:
                acc["draw"] += 1
            elif fl & rd.ActionFlags.Dispatch:
                acc["dispatch"] += 1
            elif fl & rd.ActionFlags.Clear:
                acc["clear"] += 1
            else:
                acc["other"] += 1
            walk(a.children, depth + 1, acc)
        return acc

    acc = walk(acts)
    print("actions total:", acc["total"], "| draws:", acc["draw"], "| dispatches:", acc["dispatch"],
          "| clears:", acc["clear"])

# swapchain / output info
sw = show("swapchain", "GetSwapchain")
if sw is not None:
    try:
        print("swapchain:", sw.width, "x", sw.height, "| images:", len(sw.images))
    except Exception as e:  # noqa: BLE001
        print("swapchain: (error: %s)" % e)

sdf.Shutdown()
print("VERIFY_OK")
