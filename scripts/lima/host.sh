#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
instance=rdoc-build
proxy=http://127.0.0.1:17897
action=${1:-build}
vm() { limactl shell --workdir=/ "$instance" "$@"; }
mkdir -p "$repo/local/lima-build"
if limactl list --json | python3 -c 'import json,sys; sys.exit(not any(json.loads(l)["name"] == "rdoc-build" for l in sys.stdin if l.strip()))'; then
  limactl start --tty=false "$instance"
else
  HTTP_PROXY=http://127.0.0.1:7897 HTTPS_PROXY=http://127.0.0.1:7897 \
    limactl start --tty=false --name="$instance" "$repo/scripts/lima/rdoc-build.yaml"
fi
# Lima's existing SSH master owns the forwarding; it goes away with the VM.
if ! vm curl -fsSI --max-time 10 --proxy "$proxy" https://example.com >/dev/null 2>&1; then
  ssh -F "$HOME/.lima/$instance/ssh.config" -O forward \
    -R 127.0.0.1:17897:127.0.0.1:7897 "lima-$instance"
fi
if [ "$action" = image ]; then
  # nerdctl's foreign-platform build requests these entitlements; no TCP BuildKit listener.
  vm sudo sh -c \
    'grep -q "^insecure-entitlements" /etc/buildkit/buildkitd.toml || sed -i '\''1i insecure-entitlements = ["network.host", "security.insecure"]'\'' /etc/buildkit/buildkitd.toml'
  vm sudo systemctl restart buildkit
  vm sudo env HTTP_PROXY="$proxy" HTTPS_PROXY="$proxy" ALL_PROXY="$proxy" \
    nerdctl build --platform linux/amd64 --network host \
    --build-arg HTTP_PROXY="$proxy" --build-arg HTTPS_PROXY="$proxy" --build-arg ALL_PROXY="$proxy" \
    -t rdoc-toolchain:ubuntu20.04-r16b /src/parasite/scripts/lima
  exit
fi
case "$action" in bootstrap|build|incremental|package|ide) ;; *) echo 'Usage: host.sh image|bootstrap|build|incremental|package|ide' >&2; exit 2 ;; esac
vm sudo mkdir -p /var/lib/rdoc-build/work
vm sudo nerdctl run --rm --platform linux/amd64 --network host \
  -e HTTP_PROXY="$proxy" -e HTTPS_PROXY="$proxy" -e ALL_PROXY="$proxy" \
  -v /var/lib/rdoc-build/work:/work \
  -v /src/renderdic:/src/renderdic:ro -v /src/parasite:/src/parasite:ro -v /export:/export \
  rdoc-toolchain:ubuntu20.04-r16b bash -c \
  'snapshot=$(mktemp /work/run-script.XXXXXX); cp "/src/parasite/scripts/lima/$1.sh" "$snapshot"; exec bash "$snapshot"' \
  rdoc-run "$action"
