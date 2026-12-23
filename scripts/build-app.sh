#!/bin/zsh
# Builds LocalAssistant.app, signed ad hoc for this Mac, in build/ or in the folder given as $1.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product LocalAssistant
app=${1:-build}/LocalAssistant.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources/en.lproj
cp Support/Info.plist $app/Contents/Info.plist
cp Support/en.lproj/Localizable.strings $app/Contents/Resources/en.lproj/
cp "$(swift build -c release --show-bin-path)/LocalAssistant" $app/Contents/MacOS/LocalAssistant
codesign --force --sign - $app
codesign --verify --strict $app
echo "${app:A}"
