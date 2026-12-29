#!/bin/zsh
# Builds dist/Songdrop.app and dist/Songdrop.zip. Needs only Apple's Command Line Tools.
set -e
cd "${0:A:h}/.."
app=dist/Songdrop.app
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# One build for Apple silicon and one for Intel, joined into a single app.
build() { swift build -c release --product Songdrop --scratch-path ".build/$1" --triple "$1-apple-macosx15.0" "${@:2}" }
build arm64 & arm=$!
build x86_64 & intel=$!
wait $arm
wait $intel

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$(build arm64 --show-bin-path)/Songdrop" "$(build x86_64 --show-bin-path)/Songdrop" -output "$app/Contents/MacOS/Songdrop"
xcrun strip -S -x "$app/Contents/MacOS/Songdrop"
cp scripts/Info.plist "$app/Contents/Info.plist"
swift scripts/make_icon.swift "$work/Songdrop.iconset"
iconutil -c icns "$work/Songdrop.iconset" -o "$app/Contents/Resources/Songdrop.icns"

# Apple signs shortcuts online. Without a signature, an iPhone won't open them.
/usr/bin/python3 shortcut/make_shortcut.py "$work/unsigned.shortcut"
shortcuts sign --mode anyone --input "$work/unsigned.shortcut" --output "$work/signed.shortcut"
for device in iPhone iPad; do # A shortcut is named after its file.
  cp "$work/signed.shortcut" "$app/Contents/Resources/Songdrop $device.shortcut"
done

codesign --force --sign - "$app"
rm -f dist/Songdrop.zip
ditto -c -k --keepParent "$app" dist/Songdrop.zip
echo "Built $app and dist/Songdrop.zip"
