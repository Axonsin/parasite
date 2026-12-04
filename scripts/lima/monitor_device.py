#!/usr/bin/env python3
"""Observe an already running target; does not launch, tap, stop, or change it."""
import argparse
import os
import datetime
import json
import re
import shlex
import subprocess
import time

p = argparse.ArgumentParser()
p.add_argument("package")
p.add_argument("output")
p.add_argument("--serial", default=os.environ.get("ANDROID_SERIAL"))
p.add_argument("--seconds", type=int, default=300)
args = p.parse_args()
if not re.fullmatch(r"[a-zA-Z0-9_.]+", args.package):
    p.error("invalid package")

def root(command):
    return subprocess.check_output(
        ["adb"] + (["-s", args.serial] if args.serial else []) + ["shell", "su -c " + shlex.quote(command)],
        text=True, timeout=20,
    ).replace("\r", "")

initial = root("pidof " + args.package).strip().split()
if len(initial) != 1 or not initial[0].isdigit():
    raise SystemExit("Expected one running target PID")
expected = initial[0]
begin = time.monotonic()
passed = True
with open(args.output, "w") as f:
    while True:
        elapsed = time.monotonic() - begin
        pid = root("pidof " + args.package + " || true").strip()
        same = pid == expected
        passed = passed and same
        details = root(
            "cat /proc/" + expected + "/stat; "
            "grep -E '^(Name|State|VmRSS|Threads):' /proc/" + expected + "/status; "
            "cat /proc/" + expected + "/smaps_rollup | grep -E '^(Rss|Pss):'"
        ) if same else ""
        sample = {"utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                  "elapsed_seconds": round(elapsed, 2), "expected_pid": expected,
                  "actual_pid": pid, "same_pid": same, "details": details}
        f.write(json.dumps(sample) + "\n")
        f.flush()
        print("elapsed=%ds pid=%s stable=%s" % (elapsed, pid, same), flush=True)
        if not same or elapsed >= args.seconds:
            break
        time.sleep(min(15, args.seconds - elapsed))
raise SystemExit(0 if passed else 1)
