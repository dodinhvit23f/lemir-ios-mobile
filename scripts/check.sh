#!/usr/bin/env bash
# Everything that can be verified without Xcode:
#   1. the package builds with warnings treated as errors
#   2. its tests pass
#   3. the app sources are syntactically valid
#   4. the package stays free of Apple-only frameworks
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v swift >/dev/null 2>&1; then
    version="$(cat .swift-version)"
    PATH="${HOME}/.local/opt/swift-${version}-RELEASE-ubuntu24.04/usr/bin:${PATH}"
    export PATH
fi
command -v swift >/dev/null 2>&1 || { echo "Swift not found. Run scripts/setup-swift-linux.sh"; exit 1; }

package="Packages/LemirKit"

echo "== Apple-only imports in the package"
if grep -rnE '^\s*(@[a-zA-Z_]+\s+)*import (SwiftUI|UIKit|AppKit|Security|CoreLocation|MapKit|VisionKit|Vision|PhotosUI|Charts|CoreImage|PDFKit|os|OSLog)\b' "${package}/Sources"; then
    echo "The package must not import Apple-only frameworks."
    exit 1
fi

echo "== Build"
swift build --package-path "${package}" --build-tests -Xswiftc -warnings-as-errors

echo "== Test"
swift test --package-path "${package}" -Xswiftc -warnings-as-errors

if [[ -d Lemir ]]; then
    echo "== App syntax"
    find Lemir -name '*.swift' -print0 | xargs -0 --no-run-if-empty swiftc -parse
fi

echo "All checks passed."
