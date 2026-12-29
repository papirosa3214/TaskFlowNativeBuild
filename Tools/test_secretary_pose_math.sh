#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
swiftc -D SECRETARY_POSE_STAND Sources/Core/Models/SecretaryPoseMath.swift Tests/SecretaryPoseMathTests.swift -o "$work/pose-test"
"$work/pose-test"
