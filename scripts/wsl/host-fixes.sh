#!/usr/bin/env bash
# Patch the vendored LLVM 4.0.1 tree so it builds with a modern host toolchain.
#
# LLVM 4.0.1 predates two things a current distro relies on, and the Lima flow sidestepped both
# by pinning an Ubuntu 20.04 container:
#   1. its CMake looks for an unsuffixed `python`, which modern distros no longer ship;
#   2. llvm/ADT/STLExtras.h uses intptr_t without including <cstdint>, which GCC 15 no longer
#      provides transitively.
# Both fixes touch only the build input, never the shipped layer.
set -euo pipefail

LLVM_SRC="${LLVM_SRC:-/work/llvm-4.0.1.src}"
[ -d "$LLVM_SRC" ] || { echo "missing LLVM source: $LLVM_SRC" >&2; exit 1; }

# LLVM's cross-compile flow configures a nested NATIVE project that does not inherit our CMake
# variables, so the interpreter has to be discoverable by name.
if [ ! -x /usr/local/bin/python ]; then
  ln -sf "$(command -v python3)" /usr/local/bin/python
  echo "linked /usr/local/bin/python -> $(command -v python3)"
fi

hdr="$LLVM_SRC/include/llvm/ADT/STLExtras.h"
if ! grep -q '^#include <cstdint>' "$hdr"; then
  sed -i 's|^#include <cstdlib> // for qsort|#include <cstdint> // for intptr_t\n#include <cstdlib> // for qsort|' "$hdr"
  grep -q '^#include <cstdint>' "$hdr" || { echo "failed to patch $hdr" >&2; exit 1; }
  echo "patched $hdr"
fi

# interceptor-lib's README asks for the obsolete Hello example pass to be excluded; its plugin
# fails to link against the static libraries we build.
transforms="$LLVM_SRC/lib/Transforms/CMakeLists.txt"
if grep -q '^add_subdirectory(Hello)' "$transforms"; then
  sed -i 's/^add_subdirectory(Hello)/# Excluded per interceptor-lib README: add_subdirectory(Hello)/' "$transforms"
  echo "excluded LLVM Hello pass"
fi

echo "host fixes OK"
