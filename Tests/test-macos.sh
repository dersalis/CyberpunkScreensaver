#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required for Swift/Metal framework tests" >&2; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -Onone -module-name AshesAndTechnologyTests \
    Sources/**/*.swift Tests/SimulationTests.swift -o "$TMP/SimulationTests" \
    -framework ScreenSaver -framework Metal -framework MetalKit -framework MetalPerformanceShaders \
    -framework QuartzCore -framework AppKit -framework SwiftUI -framework CoreText -framework IOKit
"$TMP/SimulationTests"
