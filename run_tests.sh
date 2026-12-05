#!/bin/sh
# Runs the Swift tests, building outside iCloud Drive in ~/Developer/Builds/Frak/.build.
cd "$(dirname "$0")" || exit 1
exec swift test --scratch-path "${FRAK_BUILD_DIR:-$HOME/Developer/Builds/Frak}/.build" "$@"
