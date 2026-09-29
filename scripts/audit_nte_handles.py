"""Summarize one process's uncapped NTE-DIAG log; outstanding != leaked.

Use the internal RenderDoc log, or a complete logcat saved from process launch.
Do not concatenate runs: pointers/resource IDs can be reused across processes.
"""
import argparse
import collections
import json
import re
from pathlib import Path


def audit(path):
    history = collections.defaultdict(list)
    active = {}
    creates = collections.Counter()
    releases = collections.Counter()
    callers = collections.Counter()
    foreign = []
    anomalies = []
    drops = collections.Counter()
    for lineno, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
        fields = dict(re.findall(r"(\w+)=([^ ]+)", line))
        if "NTECREATE:" in line:
            key = (fields["manager"], fields["id"])
            creates[fields["type"]] += 1
            if key in active:
                anomalies.append({"line": lineno, "duplicate_id": key})
            active[key] = fields
            for value in {fields["obj"], fields["real"]}:
                history[value].append(fields)
        elif "NTERELEASE:" in line:
            key = (fields["manager"], fields["id"])
            releases[fields["type"]] += 1
            creation = active.pop(key, None)
            if not creation or creation["obj"] != fields["obj"]:
                anomalies.append({"line": lineno, "unmatched_release": fields})
        elif "NTECALL:" in line:
            callers[fields["caller"]] += 1
        elif "NTEDESTROY:" in line and "libframeestimationVK.so" in line:
            fields["function"] = line.split("NTEDESTROY: ")[1].split()[0]
            fields["line"] = lineno
            fields["prior_creations"] = history[fields["obj"]].copy()
            fields["live_matches"] = [
                c for c in fields["prior_creations"]
                if (c["manager"], c["id"]) in active
            ]
            foreign.append(fields)
        elif "dropping implausible handle" in line:
            drops[line.split("Warning - ")[-1].strip()] += 1
    return {
        "source": str(path),
        "scope": "types 2/3/14/15/17/18; missing records alone do not prove invalidity",
        "creates_by_type": creates, "releases_by_type": releases,
        "outstanding_by_type_not_leaks": collections.Counter(v["type"] for v in active.values()),
        "create_callers": callers, "drops": drops,
        "framegen_destroy_count": len(foreign), "framegen_destroys": foreign,
        "lifecycle_anomalies": anomalies,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    print(json.dumps(audit(args.log), indent=2, ensure_ascii=False))
