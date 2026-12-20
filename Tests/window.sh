#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .context/tmp
app=.context/tmp/Probe.app
WINDOW_TEST=1 ./build.sh "$app"
"$app/Contents/MacOS/Pool"
