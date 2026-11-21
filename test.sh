#!/usr/bin/env bash
# Runs the tests with Swift Testing. With only the Command Line Tools, the
# compiler doesn't find Swift Testing's macro plugin by itself, so point it
# there; Xcode finds it without help.
set -euo pipefail
cd "$(dirname "$0")"

PLUGINS="$(xcode-select -p 2>/dev/null)/usr/lib/swift/host/plugins/testing"
args=()
[ -d "$PLUGINS" ] && args=(-Xswiftc -plugin-path -Xswiftc "$PLUGINS")

swift test ${args[@]+"${args[@]}"} "$@"
