#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
swiftc -D SECRETARY_VISION_STAND Sources/Core/Models/SecretaryVisionWire.swift Tests/SecretaryVisionWireTests.swift -o "$work/vision-wire-test"
"$work/vision-wire-test"
