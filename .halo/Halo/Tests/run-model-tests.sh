#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
QA_DIR="$(mktemp -d "${TMPDIR:-/tmp}/halo-model-tests.XXXXXX")"
trap 'rm -rf "$QA_DIR"' EXIT
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 \
  -module-cache-path "$QA_DIR/module-cache" -F Vendor/Sparkle -framework Sparkle -Xlinker -rpath -Xlinker "$PWD/Vendor/Sparkle" \
  $(find Sources -name '*.swift' ! -name App.swift -print | sort) Tests/ModelTests.swift -o "$QA_DIR/model-tests" \
  -framework AppKit -framework SwiftUI -framework ScreenCaptureKit -framework WebKit \
  -framework IOKit -framework CoreImage
"$QA_DIR/model-tests"
