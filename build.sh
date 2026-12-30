#!/bin/zsh
# Tests, builds and locks down build/Toggles.app. Installs nothing. To install as well, run ./install.sh.
# With --test, it only runs the tests.
set -eu
cd "${0:a:h}"
[[ $# == 0 || $* == --test ]] || { print -u2 "Usage: ./build.sh [--test]"; exit 2 }
rm -rf build
app=build/Toggles.app
bin=$app/Contents/MacOS/Toggles
mkdir -p "${bin:h}"
fail() { print -u2 "REFUSED: $1"; rm -rf "$app"; exit 1 }

# For the app and its tests. The last part lets default values of parameters use the main thread, as Swift 6 always does.
swift=(xcrun swiftc -O -warnings-as-errors -enable-upcoming-feature IsolatedDefaultValues)

print "Testing..."
pids=() ran=()
run_tests() {  # name, then the files it tests
    { $swift "${@:2}" "Tests/$1/main.swift" -o "build/$1-tests" && "build/$1-tests" } > "build/$1.log" 2>&1 &
    pids+=($!)
    ran+=($1)
}
for part in Flip Awake; do run_tests $part "Sources/Features/$part.swift"; done
run_tests Headset Sources/Devices/Inzone/Headset.swift
run_tests Accessories Sources/Devices/{Bluetooth/Accessories,Device}.swift
run_tests Usage Sources/Features/AppUsage.swift Activity/UsageCounter.swift
run_tests Network Sources/Features/NetworkReadings.swift
run_tests StayActive Sources/{Features/StayActive,App/Permission,App/Timers}.swift
run_tests Settings Sources/{App/Settings,Features/Awake}.swift
run_tests Visibility Sources/App/Visibility.swift
run_tests Permission Sources/App/Permission.swift
run_tests Mice Sources/Devices/Logitech/{Mice,HIDPP}.swift
feature=(Sources/{Devices/Logitech/{ThumbButton,MouseFeature,HIDPP},Devices/Device,App/Settings,Features/Awake}.swift)
run_tests ThumbButton $feature
run_tests Outbox Sources/Devices/Logitech/Outbox.swift $feature
run_tests Readings Sources/Features/{Readings,SensorMessage}.swift
run_tests Fans Sources/Features/{SensorMessage,SensorChip}.swift Fans/Helper/{FanControl,FanWriter}.swift
run_tests Setup Fans/Setup/Steps.swift
# The real features, with pretend hardware.
features=(Sources/**/*.swift)
features=(${features:#Sources/App/main.swift} Tests/Fakes.swift)
for part in Hidden Features Devices MenuBar; do run_tests $part $features; done
ok=1
for pid in $pids; do wait $pid || ok=0; done
cat build/*.log
(( ok )) || fail "tests failed"
left=(Tests/*/main.swift(:h:t))
left=(${${left:|ran}:#Panel})  # Tests/pictures.sh runs that one
(( ! $#left )) || fail "build.sh doesn't run Tests/${(j:, Tests/:)left}"

[[ ${1-} != --test ]] || { print "\nAll suites passed."; exit 0 }

print "Building..."
$swift -target "$(uname -m)-apple-macos15.0" Sources/**/*.swift -o "$bin"
cp Info.plist "$app/Contents/Info.plist"
mkdir "$app/Contents/Resources"
cp Icon/Toggles.icns "$app/Contents/Resources/"

no_foreign_libraries() { ! otool -L "$1" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/Library/Frameworks|/usr/lib)/' || fail "$1 links to a non-Apple library" }
# What isn't sandboxed may use only these frameworks, and the app nothing for networking.
only_basic_frameworks() { ! otool -L "$1" | grep -E '/Frameworks/' | grep -vE '/(AppKit|CoreFoundation|CoreGraphics|Foundation|IOKit)\.framework/' || fail "$1 links to an unexpected framework" }
# Functions that none of the programs may use. The last ones are Swift's names, such as for reading a file or an address.
never='^ *_(socket|connect|getaddrinfo|system|popen|posix_spawnp?|execl|execle|execlp|execv|execve|execvP|execvp|dlopen|syscall|CFSocket.*|CFStreamCreate.*|nw_.*|CGEvent(Create)?Keyboard.*)$|\$s7Network|10Foundation.*10contentsOf|NSURLSession|NSTask'

# The fan helper, inside the app that sets it up, inside Toggles.
setup="$app/Contents/Helpers/Fan Helper Setup.app"
helper="$setup/Contents/Resources/local.toggles.fans"
mkdir -p "$setup/Contents/"{MacOS,Resources}
xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" Sources/Features/{SensorMessage,SensorChip}.swift Fans/Helper/*.swift -o "$helper"
codesign --force --sign - --options runtime --identifier local.toggles.fans "$helper"
codesign --verify --strict "$helper" || fail "bad helper signature"
no_foreign_libraries "$helper"
only_basic_frameworks "$helper"
nm -u "$helper" | grep -E "$never"'|^ *_(dlsym|fork|fopen|open|unlink|rename|chmod|chown)$|NSFileManager|NSKeyedUnarchiver' && fail "the helper uses something it shouldn't"
cp Fans/Helper/local.toggles.fans.plist Icon/Toggles.icns "$setup/Contents/Resources/"
xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" Fans/Setup/*.swift -o "$setup/Contents/MacOS/Fan Helper Setup"
cp Fans/Setup/Info.plist "$setup/Contents/"
helper_hash=$(codesign -dvvv "$helper" 2>&1 | sed -n 's/^CDHash=//p')
job_hash=$(shasum -a 256 < Fans/Helper/local.toggles.fans.plist | cut -d' ' -f1)
[[ $#helper_hash == 40 && $#job_hash == 64 ]] || fail "couldn't work out the fan helper's hashes"
plutil -replace FanHelperHash -string "$helper_hash" "$setup/Contents/Info.plist"
plutil -replace FanJobHash -string "$job_hash" "$setup/Contents/Info.plist"
codesign --force --sign - --options runtime "$setup"
codesign --verify --strict "$setup" || fail "bad setup signature"
no_foreign_libraries "$setup/Contents/MacOS/Fan Helper Setup"
only_basic_frameworks "$setup/Contents/MacOS/Fan Helper Setup"
nm -u "$setup/Contents/MacOS/Fan Helper Setup" | grep -E "$never" && fail "the setup app uses something it shouldn't"

# The activity helper. Only Toggles can connect to an XPC service inside it.
service="$app/Contents/XPCServices/local.toggles.activity.xpc"
activity="$service/Contents/MacOS/Toggles Activity"
mkdir -p "${activity:h}"
xcrun swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos15.0" Sources/Features/AppUsage.swift Activity/*.swift -o "$activity"
cp Activity/Info.plist "$service/Contents/"
codesign --force --sign - --options runtime "$service"
codesign --verify --strict "$service" || fail "bad activity helper signature"
no_foreign_libraries "$activity"
only_basic_frameworks "$activity"
nm -u "$activity" | grep -E "$never"'|^ *_(dlsym|fork|fopen|open|unlink|rename|chmod|chown|kill|CGEvent.*|AXUIElement.*)$|NSFileManager|NSKeyedUnarchiver|NSPasteboard|Sec(Item|Keychain)' && fail "the activity helper uses something it shouldn't"

# Signed for this Mac only ("-"), with the hardened runtime (blocks code injection) and the sandbox.
codesign --force --sign - --options runtime --entitlements Toggles.entitlements "$app"

# Stop if the result has anything it shouldn't.
codesign --verify --strict "$app" || fail "bad signature"
codesign -dv "$app" 2>&1 | grep -q 'flags=.*runtime' || fail "hardened runtime is off"
ents=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - - | tr -d '{}' | tr ',' '\n' | sort | paste -sd, -)
[[ $ents == '"com.apple.security.app-sandbox":true,"com.apple.security.device.serial":true,"com.apple.security.device.usb":true,"com.apple.security.temporary-exception.iokit-user-client-class":["AppleSMCClient"],"com.apple.security.temporary-exception.mach-lookup.global-name":["local.toggles.fans"]' ]] || fail "unexpected entitlements: $ents"
no_foreign_libraries "$bin"
# Swift's own support code uses dlsym here, so that one is allowed. The sandbox applies whatever is called.
! otool -L "$bin" | grep -E '/(Network|CFNetwork|WebKit|JavaScriptCore|MultipeerConnectivity)\.framework/' || fail "links to a networking framework"
nm -u "$bin" | grep -E "$never"'|^ *_(AXUIElement|CGWindowList|CGDisplay)|NSPasteboard|Sec(Item|Keychain)' && fail "uses something it shouldn't"

print "Built $app"
codesign -dvvv "$app" 2>&1 | grep '^CDHash='
