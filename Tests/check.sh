#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Tests/physics.sh
Tools/test-audio.sh
swiftc -O Sources/Pond.swift Sources/Koi.swift Tests/KoiTests.swift -o .context/tmp/koi-tests
.context/tmp/koi-tests
swiftc -O -target arm64-apple-macosx15.0 Sources/{Pond,Koi,Garden,Audio,Showcase}.swift Tests/GardenTests.swift -o .context/tmp/garden-tests
.context/tmp/garden-tests
swiftc -O -whole-module-optimization Sources/{Pond,Harbor}.swift Tests/HarborTests.swift -o .context/tmp/harbor-tests
.context/tmp/harbor-tests
swiftc -O -whole-module-optimization Sources/{Pond,Harbor,Koi,Garden,BellSong,Play}.swift Tests/PlayTests.swift -o .context/tmp/play-tests
.context/tmp/play-tests
