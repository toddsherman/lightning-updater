#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/firmware.sh
mkdir -p .build
swiftc -swift-version 6 -warnings-as-errors -D TESTING Sources/{Protocol,Session,WiFi,Workflow,Releases}.swift Tests/Checks.swift -o .build/checks
.build/checks
python3 Tests/loopback.py
