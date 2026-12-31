#!/bin/sh
# Debug build that gets the current macOS look, for scripts/preview.sh (see build-app.sh for why)
cd "$(dirname "$0")/.."
exec swift build -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$(xcrun --show-sdk-version)"
