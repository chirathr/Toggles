#!/bin/zsh
# Builds Toggles, puts it in /Applications and opens it. Needs no sudo.
set -eu
cd "${0:a:h}"
hash_of() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p' }
installed=/Applications/Toggles.app
if [[ -e $installed && $(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null) != local.toggles ]]; then
    print -u2 "REFUSED: $installed is another app with the same name. Move it away first."
    exit 1
fi

./build.sh
old=$([[ -d $installed ]] && hash_of "$installed" || true)
new=$(hash_of build/Toggles.app)

if [[ $old == $new ]]; then
    print "\nThis exact version is already installed."
else
    pkill -U $UID -f "^$installed/Contents/MacOS/Toggles" && sleep 1 || true
    # The permission covers one exact build, so clear the old one to avoid a confusing leftover entry.
    [[ -z $old ]] || tccutil reset All local.toggles
    rm -rf "$installed"
    cp -R build/Toggles.app "$installed"
    codesign --verify --strict "$installed"
    print "\nInstalled. To reverse the wheel, give it permission:"
    print "System Settings → Privacy & Security → System & App Protection Override → + → Toggles"
fi
rm -rf build
open "$installed"
