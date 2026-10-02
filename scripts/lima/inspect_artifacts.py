#!/usr/bin/env python3
"""Validate ARM64 ELF deliverables and record matching runtime sections/Build IDs."""
import hashlib
import json
import mmap
import pathlib
import struct
import sys

def inspect(path):
    with open(path, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        h = struct.unpack_from("<16sHHIQQQIHHHHHH", data)
        assert h[0][:6] == b"\x7fELF\x02\x01", (path, "not ELF64 little endian")
        assert h[2] == 183, (path, "not AArch64")
        assert h[1] in (2, 3), (path, "not executable/shared object")
        assert h[11] == 64 and 0 < h[12] < 65535
        sections = [struct.unpack_from("<IIQQQQIIQQ", data, h[6] + i * h[11])
                    for i in range(h[12])]
        strings = sections[h[13]]
        shstrings = data[strings[4]:strings[4] + strings[5]]
        def string(table, offset):
            return table[offset:table.find(b"\0", offset)].decode("utf-8", "replace")
        named = {string(shstrings, s[0]): s for s in sections}
        runtime = {}
        for name, s in named.items():
            if s[2] & 2:
                digest = "NOBITS" if s[1] == 8 else hashlib.sha256(data[s[4]:s[4]+s[5]]).hexdigest()
                runtime[name] = {"address": s[3], "size": s[5], "sha256": digest}
        build_id = None
        if ".note.gnu.build-id" in named:
            s = named[".note.gnu.build-id"]
            namesz, descsz, kind = struct.unpack_from("<III", data, s[4])
            assert kind == 3
            offset = s[4] + 12 + ((namesz + 3) // 4) * 4
            build_id = data[offset:offset + descsz].hex()
        exports = set()
        if ".dynsym" in named:
            s = named[".dynsym"]
            names = sections[s[6]]
            table = data[names[4]:names[4] + names[5]]
            for offset in range(s[4], s[4] + s[5], s[9]):
                name, info, other, index, _, _ = struct.unpack_from("<IBBHQQ", data, offset)
                if index and info >> 4 in (1, 2) and other & 3 == 0:
                    exports.add(string(table, name))
        needed = []
        if ".dynamic" in named:
            s = named[".dynamic"]
            names = sections[s[6]]
            table = data[names[4]:names[4] + names[5]]
            for offset in range(s[4], s[4] + s[5], 16):
                tag, value = struct.unpack_from("<qQ", data, offset)
                if tag == 1:
                    needed.append(string(table, value))
        return {"file": path.name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                "elf_type": h[1], "machine": "AArch64", "build_id": build_id,
                "has_debug_info": ".debug_info" in named and named[".debug_info"][5] > 0,
                "needed": needed, "runtime_sections": runtime}, exports

def main():
    directory = pathlib.Path(sys.argv[1])
    names = ["libVkLayer_GLES_RenderDoc.so", "libVkLayer_GLES_RenderDoc.so.dbg",
             "libVkLayer_GLES_RenderDoc.stripped.so", "rdoc-trigger", "rdoc-capture"]
    records = []
    required = {"VK_LAYER_RENDERDOC_CaptureGetInstanceProcAddr",
                "VK_LAYER_RENDERDOC_CaptureGetDeviceProcAddr"}
    for name in names:
        record, exports = inspect(directory / name)
        assert record["build_id"], (name, "missing Build ID")
        if name.startswith("libVkLayer"):
            assert record["elf_type"] == 3 and required <= exports, (name, "missing layer exports")
            record["layer_exports"] = sorted(required)
        records.append(record)
    assert records[0]["sha256"] == records[1]["sha256"], "full symbols copy differs"
    assert records[0]["has_debug_info"] and not records[2]["has_debug_info"], "debug/stripped variants incorrect"
    assert records[0]["build_id"] == records[2]["build_id"], "stripped Build ID differs"
    assert records[0]["runtime_sections"] == records[2]["runtime_sections"], "stripping changed runtime sections"
    assert not records[3]["needed"], "trigger is not static"
    assert "libVkLayer_GLES_RenderDoc.so" in records[4]["needed"], "capture helper does not link matching layer"
    print(json.dumps({"passed": True, "artifacts": records}, indent=2))

if __name__ == "__main__":
    main()
