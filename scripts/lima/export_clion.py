#!/usr/bin/env python3
"""Map the tested Android compile database to local source/header mirrors for CLion."""
import json
from pathlib import Path
import shlex
import subprocess

repo = Path(__file__).resolve().parents[2]
output = repo / "local/lima-build/clion"
mirror = output / "work"
mirror.mkdir(parents=True, exist_ok=True)
subprocess.run(["tar", "-xzf", str(output / "headers.tar.gz"), "-C", str(mirror)], check=True)
clang = subprocess.check_output(["xcrun", "--find", "clang"], text=True).strip()
clangxx = subprocess.check_output(["xcrun", "--find", "clang++"], text=True).strip()
maps = [("/src/renderdic", str(repo.parent / "renderdic")),
        ("/src/parasite", str(repo)), ("/work", str(mirror))]

def local_path(value):
    for source, dest in maps:
        value = value.replace(source, dest)
    return value

for project in ("renderdic", "parasite"):
    commands = json.loads((output / (project + ".raw.json")).read_text())
    mapped = []
    for entry in commands:
        args = shlex.split(entry["command"])
        # Only local code analysis uses Xcode Clang. Real builds keep r16b in Lima.
        args[0] = clangxx if args[0].endswith("++") else clang
        args = [local_path(arg) for arg in args if not arg.startswith("--gcc-toolchain=")]
        directory = Path(local_path(entry["directory"]))
        directory.mkdir(parents=True, exist_ok=True)
        file = local_path(entry["file"])
        if not Path(file).is_file():
            raise SystemExit("Missing source: " + file)
        mapped.append({"directory": str(directory), "arguments": args, "file": file})
    destination = output / project
    destination.mkdir(exist_ok=True)
    (destination / "compile_commands.json").write_text(json.dumps(mapped, indent=2) + "\n")
    print(project + ": " + str(len(mapped)) + " Android compilation contexts -> " + str(destination))
