#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
bash "$repo/scripts/lima/host.sh" ide
python3 "$repo/scripts/lima/export_clion.py"
