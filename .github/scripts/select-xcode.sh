#!/bin/bash
# MCP SDK 1.0.0 requires Swift 6.2.3. Xcode 26.3 or later supplies it.
set -euo pipefail

has_required_xcode() {
    version=$(xcodebuild -version | awk 'NR==1 {print $2}')
    awk -v version="$version" 'BEGIN { split(version, v, "."); exit !(v[1] > 26 || (v[1] == 26 && v[2] >= 3)) }'
}

if ! has_required_xcode; then
    newest=$(printf '%s\n' /Applications/Xcode_26*.app | sort -V | tail -1)
    if [ ! -d "$newest" ]; then
        echo "Xcode 26.3 or later is required. Installed:" >&2
        ls -d /Applications/Xcode*.app >&2
        exit 1
    fi
    sudo xcode-select -s "$newest"
fi

if ! has_required_xcode; then
    echo "Xcode 26.3 or later is required. Selected: $version" >&2
    exit 1
fi
xcodebuild -version
