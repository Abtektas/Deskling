#!/bin/zsh
# Builds LocalAssistant.app in build/ or in the folder given as $1.
# Signs with $SIGN_IDENTITY or the identity in the git-ignored file signing.local, else ad hoc.
# With an ad-hoc signature macOS asks for permissions again after every build.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product LocalAssistant
app=${1:-build}/LocalAssistant.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources/en.lproj
cp Support/Info.plist $app/Contents/Info.plist
cp Support/en.lproj/Localizable.strings $app/Contents/Resources/en.lproj/
cp "$(swift build -c release --show-bin-path)/LocalAssistant" $app/Contents/MacOS/LocalAssistant
identity=${SIGN_IDENTITY:-}
[[ -z $identity && -f signing.local ]] && identity=$(<signing.local)
codesign --force --timestamp=none --sign "${identity:--}" $app
codesign --verify --strict $app
echo "${app:A}"
