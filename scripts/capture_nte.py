# RenderDic NTE capture - attach to running target and save one frame.
# usage: python capture_nte.py [ident]   (default ident 38920, from logcat "Listening for target control on XXXXX")
import sys, os, time

RDPY_DIR = os.environ.get("RDPY_DIR", os.path.join(os.environ.get("TEMP", "."), "rdoc0", "rdpy"))

def main():
    ident = int(sys.argv[1]) if len(sys.argv) > 1 else 38920
    sys.path.insert(0, RDPY_DIR)
    os.add_dll_directory(RDPY_DIR)
    import renderdoc as rd

    rd.InitialiseReplay(rd.GlobalEnvironment(), [])
    p = rd.GetDeviceProtocolController("adb")
    devs = p.GetDevices()
    if not devs:
        print("no adb device"); return 1
    u = "adb://" + devs[0]
    p.StartRemoteServer(u)
    print("host:", u)

    tgt = rd.CreateTargetControl(u, ident, "capcli", True)
    if not tgt:
        print("target control connect FAILED (is the game running with renderdoc inside?)"); return 1
    print("connected to ident", ident)

    tgt.TriggerCapture(1)
    print("capture triggered, waiting...")
    cap, s = None, time.time()
    while time.time() - s < 180:
        m = tgt.ReceiveMessage(None)
        if m:
            if m.type == 4:  # NewCapture
                cap = m.newCapture
                print(f"CAPTURE_DONE frame={cap.frameNumber} path={cap.path}")
                break
            elif m.type == 6:
                print(f"  t={time.time()-s:.0f}s registering API")
        time.sleep(0.5)
    tgt.Shutdown()
    if not cap:
        print("CAPTURE TIMEOUT"); return 2
    print("DEVPATH=" + cap.path)
    return 0

if __name__ == "__main__":
    sys.exit(main())
