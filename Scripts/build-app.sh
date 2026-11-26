#!/bin/zsh
# Builds Phantasie.app (Release, ad hoc signed, debug symbols stripped) from Phantasie.xcodeproj.
# Optional argument: output folder (default .build). The app lands at <folder>/Phantasie.app,
# DerivedData under <folder>/DerivedData.
set -eu
cd "${0:A:h:h}"
out="${1:-.build}"
out="${out:A}"
derived="$out/DerivedData"
app="$out/Phantasie.app"
built="$derived/Build/Products/Release/Phantasie.app"

mkdir -p "$out"
xcodebuild -quiet -project Phantasie.xcodeproj -scheme Phantasie -configuration Release \
    -derivedDataPath "$derived" \
    CODE_SIGN_IDENTITY="-" CLANG_ENABLE_CODE_COVERAGE=NO \
    build

[[ -d "$built" ]] || { print -u2 "Build product not found: $built"; exit 1; }
rm -rf "$app"
ditto "$built" "$app"

# Strip local symbols from the executable and the framework, then re-sign them (stripping breaks the seal).
framework="$app/Contents/Frameworks/PhantasieCore.framework"
strip -S -x "$app/Contents/MacOS/Phantasie"
strip -S -x "$framework/Versions/A/PhantasieCore"
codesign --force --sign - "$framework"
codesign --force --sign - "$app"

print "Built $app"
