#!/bin/zsh
# Builds MouseMenu, puts it in /Applications and opens it. Needs no sudo.
set -eu
cd "${0:a:h}"
hash_of() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p' }
installed=/Applications/MouseMenu.app

./build.sh
old=$([[ -d $installed ]] && hash_of "$installed" || true)
new=$(hash_of build/MouseMenu.app)

if [[ $old == $new ]]; then
    print "\nThis exact version is already installed."
else
    pkill -x MouseMenu && sleep 1 || true
    # The permission covers one exact build, so clear the old one to avoid a confusing leftover entry.
    [[ -z $old ]] || tccutil reset All local.mousemenu
    rm -rf "$installed"
    cp -R build/MouseMenu.app "$installed"
    codesign --verify --strict "$installed"
    print "\nInstalled. To reverse the wheel, give it permission:"
    print "System Settings → Privacy & Security → System & App Protection Override → + → MouseMenu"
fi
rm -rf build
open "$installed"
