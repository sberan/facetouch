#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
swiftc Sources/FaceTouchDetector.swift Sources/CheckHistory.swift Tests/main.swift -o .build/tests/battery-pause
.build/tests/battery-pause
