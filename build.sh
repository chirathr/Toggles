#!/bin/zsh
# Tests, builds and locks down build/Toggles.app. Installs nothing. To install as well, run ./install.sh.
set -eu
cd "${0:a:h}"
rm -rf build
app=build/Toggles.app
bin=$app/Contents/MacOS/Toggles
mkdir -p "${bin:h}"
fail() { print -u2 "REFUSED: $1"; rm -rf "$app"; exit 1 }

print "Testing..."
pids=()
for part in Flip Button Mice Awake Readings; do
    { xcrun swiftc -O -warnings-as-errors "Sources/$part.swift" "Tests/$part/main.swift" -o "build/$part-tests" && "build/$part-tests" } > "build/$part.log" 2>&1 &
    pids+=($!)
done
ok=1
for pid in $pids; do wait $pid || ok=0; done
cat build/*.log
(( ok )) || fail "tests failed"

print "Building..."
xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" Sources/*.swift -o "$bin"
cp Info.plist "$app/Contents/Info.plist"
mkdir "$app/Contents/Resources"
cp Icon/Toggles.icns "$app/Contents/Resources/"

# Signed for this Mac only ("-"), with the hardened runtime (blocks code injection) and the sandbox.
codesign --force --sign - --options runtime --entitlements Toggles.entitlements "$app"

# Stop if the result has anything it shouldn't.
codesign --verify --strict "$app" || fail "bad signature"
codesign -dv "$app" 2>&1 | grep -q 'flags=.*runtime' || fail "hardened runtime is off"
ents=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - - | tr -d '{}' | tr ',' '\n' | sort | paste -sd, -)
[[ $ents == '"com.apple.security.app-sandbox":true,"com.apple.security.device.usb":true,"com.apple.security.temporary-exception.iokit-user-client-class":["AppleSMCClient"]' ]] || fail "unexpected entitlements: $ents"
otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/Library/Frameworks|/usr/lib)/' && fail "links to a non-Apple library"
nm -u "$bin" | grep -E '_(socket|connect|getaddrinfo|system|popen|posix_spawn|execv|dlopen|CGEventPost|AXUIElement|CGWindowList|CGDisplay)|NSURLSession|NSTask|NSPasteboard|Sec(Item|Keychain)' && fail "uses something it shouldn't"

print "Built $app"
codesign -dvvv "$app" 2>&1 | grep '^CDHash='
