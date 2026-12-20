#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .context/tmp
out="$(mktemp -d .context/tmp/physics.XXXXXX)"
trap 'rm -f "$out/tests"; rmdir "$out"' EXIT
swiftc -O -whole-module-optimization Sources/Pond.swift Tests/Physics.swift -o "$out/tests"
"$out/tests"
