#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .context/tmp/audio
swiftc -target arm64-apple-macosx15.0 -O -whole-module-optimization Sources/Audio.swift Tests/Sound.swift -o .context/tmp/audio/check
.context/tmp/audio/check "$@"
