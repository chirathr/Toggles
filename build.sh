#!/bin/zsh
# Tests, builds and locks down both apps in ./build. Installs nothing and needs no sudo.
set -eu
cd "${0:a:h}"
rm -rf build

# build_app <name> <its logic file> <the exact entitlements allowed>
build_app() {
    local name=$1 logic=$1/Sources/$2 allowed=$3
    local app=build/$name.app bin=build/$name.app/Contents/MacOS/$name
    mkdir -p "${bin:h}"
    print "\n== $name"

    xcrun swiftc -O -warnings-as-errors "$logic" "$name/Tests/main.swift" -o "build/$name-tests"
    "build/$name-tests"

    xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" "$logic" "$name/Sources/main.swift" -o "$bin"
    cp "$name/Info.plist" "$app/Contents/Info.plist"

    # Signed for this Mac only ("-"), with the hardened runtime (blocks code injection) and the sandbox.
    codesign --force --sign - --options runtime --entitlements "$name/$name.entitlements" "$app"

    # Stop if the result has anything it shouldn't.
    fail() { print -u2 "REFUSED: $1"; rm -rf "$app"; exit 1 }
    codesign --verify --strict "$app" || fail "bad signature"
    codesign -dv "$app" 2>&1 | grep -q 'flags=.*runtime' || fail "hardened runtime is off"
    local ents=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - - | tr -d '{}' | tr ',' '\n' | sort | paste -sd, -)
    [[ $ents == $allowed ]] || fail "unexpected entitlements: $ents"
    otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/Library/Frameworks|/usr/lib)/' && fail "links to a non-Apple library"
    nm -u "$bin" | grep -E '_(socket|connect|getaddrinfo|system|popen|posix_spawn|execv|dlopen|CGEventPost|AXUIElement|CGWindowList|CGDisplay)|NSURLSession|NSTask|NSPasteboard|Sec(Item|Keychain)' && fail "uses something it shouldn't"

    print "Built $app"
    codesign -dvvv "$app" 2>&1 | grep '^CDHash='
}

build_app WheelFlip Flip.swift '"com.apple.security.app-sandbox":true'
build_app ThumbButton Button.swift '"com.apple.security.app-sandbox":true,"com.apple.security.device.usb":true'
