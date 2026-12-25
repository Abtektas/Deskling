#!/bin/zsh
# Builds the app in build/ or in the folder given as $1.
# Signs with $SIGN_IDENTITY or the identity in the git-ignored file signing.local, else ad hoc.
# With an ad-hoc signature macOS asks for permissions again after every changed build.
set -euo pipefail
cd "${0:A:h}/.."

# The only place that sets the app's name, bundle identifier and history folder.
name=Deskling

# The Command Line Tools lack the FoundationModels macro plugin, and the code uses macOS 27 types.
sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || echo 0)
if [[ $(xcode-select -p 2>/dev/null) == *CommandLineTools* || ${sdk%%.*} -lt 27 ]]; then
    echo "Xcode 27 or later is required. Install it, then select it with: sudo xcode-select -s /Applications/Xcode.app" >&2
    exit 1
fi

swift build -c release --product App
app=${1:-build}/$name.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources/en.lproj
sed "s/@APP_NAME@/$name/g" Support/Info.plist > $app/Contents/Info.plist
cp Support/en.lproj/Localizable.strings $app/Contents/Resources/en.lproj/
cp Support/AppIcon.icns $app/Contents/Resources/
# A new file instead of new contents: macOS kills a running app whose signed file changes under it.
rm -f $app/Contents/MacOS/$name
cp "$(swift build -c release --show-bin-path)/App" $app/Contents/MacOS/$name
# Without the debug symbols, which hold the paths of the Mac that built it.
strip -Sx $app/Contents/MacOS/$name
identity=${SIGN_IDENTITY:-}
[[ -z $identity && -f signing.local ]] && identity=$(<signing.local)
# The hardened runtime keeps other programs from loading code into the app and using its permissions.
codesign --force --timestamp=none --options runtime --entitlements Support/App.entitlements --sign "${identity:--}" $app
codesign --verify --strict $app
echo "${app:A}"
