#!/usr/bin/env python3
"""Fetch the pinned Florida frida-gadget build into tools/frida/.

Florida (github.com/Ylarod/Florida) rebuilds frida upstream with anti-detection
patches. Release binaries stopped at 17.6.0 (the CI pipeline broke against the
frida 17.7+ source restructure), so that release is the pinned source of truth.

This is the "bundled" source of rdoc.sh's frida_source config. TODO(frida_source):
extended - adopt an external gadget .so like the capture layer's extended source;
official - fetch the unpatched upstream gadget (latest, no anti-detection patches).
Both need a scan/record flow before frida_prepare accepts them.

The artifact is third-party and deliberately not committed to git; this script
materialises it before scripts/build_module_zip.sh runs. The sha256 below is
pinned from the first verified download; a mismatch aborts.
"""
import gzip
import hashlib
import pathlib
import sys
import urllib.request

URL = "https://github.com/Ylarod/Florida/releases/download/17.6.0/florida-gadget-17.6.0-android-arm64.so.gz"
# sha256 of the decompressed florida-gadget-17.6.0-android-arm64.so
EXPECTED_SHA256 = "6daf0515856c06dcdf691b3554beed0d2cd04aeea600d3e2115c283b6d43d7a7"
OUT = pathlib.Path(__file__).resolve().parent.parent / "tools" / "frida" / "libfrida_gadget.so"


def main() -> int:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    if OUT.exists():
        digest = hashlib.sha256(OUT.read_bytes()).hexdigest()
        if EXPECTED_SHA256 and digest != EXPECTED_SHA256:
            print(f"ERROR: existing {OUT.name} sha256 {digest} != pinned {EXPECTED_SHA256}", file=sys.stderr)
            return 1
        print(f"already present: {OUT} ({OUT.stat().st_size} bytes, sha256 {digest})")
        return 0

    tmp = OUT.with_suffix(".gz.tmp")
    print(f"downloading {URL}")
    with urllib.request.urlopen(URL) as resp, tmp.open("wb") as f:
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
    data = gzip.decompress(tmp.read_bytes())
    tmp.unlink()
    digest = hashlib.sha256(data).hexdigest()
    if EXPECTED_SHA256 and digest != EXPECTED_SHA256:
        print(f"ERROR: downloaded sha256 {digest} != pinned {EXPECTED_SHA256}", file=sys.stderr)
        return 1
    OUT.write_bytes(data)
    print(f"written {OUT} ({len(data)} bytes)")
    print(f"sha256 {digest}")
    if not EXPECTED_SHA256:
        print("pin this hash in EXPECTED_SHA256 before committing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
