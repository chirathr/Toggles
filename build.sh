#!/bin/zsh
# Tests, builds and locks down WheelFlip.app in ./build. Installs nothing and needs no sudo.
set -eu
cd "${0:a:h}"
rm -rf build
app=build/WheelFlip.app
bin=$app/Contents/MacOS/WheelFlip
mkdir -p "${bin:h}"

xcrun swiftc -O -warnings-as-errors Sources/Flip.swift Tests/main.swift -o build/tests
build/tests

xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" Sources/Flip.swift Sources/main.swift -o "$bin"
cp Info.plist "$app/Contents/Info.plist"

# Signed for this Mac only ("-"), with the hardened runtime (blocks code injection) and the sandbox.
codesign --force --sign - --options runtime --entitlements WheelFlip.entitlements "$app"

# Stop if the result has anything it shouldn't.
fail() { print -u2 "REFUSED: $1"; rm -rf "$app"; exit 1 }
codesign --verify --strict "$app" || fail "bad signature"
codesign -dv "$app" 2>&1 | grep -q 'flags=.*runtime' || fail "hardened runtime is off"
ents=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - -)
[[ $ents == '{"com.apple.security.app-sandbox":true}' ]] || fail "unexpected entitlements: $ents"
otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/Library/Frameworks|/usr/lib)/' && fail "links to a non-Apple library"
nm -u "$bin" | grep -E '_(socket|connect|getaddrinfo|system|popen|posix_spawn|execv|dlopen|CGEventPost|AXUIElement|CGWindowList|CGDisplay)|NSURLSession|NSTask|NSPasteboard|Sec(Item|Keychain)' && fail "uses something it shouldn't"

print "\nBuilt $app"
codesign -dvvv "$app" 2>&1 | grep '^CDHash='
