#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Native verification requires macOS 14+ with Xcode installed." >&2
  exit 1
fi
xcodebuild -version
swift --version
swift test
xcodebuild -project FileTriage.xcodeproj -scheme FileTriage -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
echo "Core tests and unsigned app build passed. Signed sandbox and UI checks remain manual."
