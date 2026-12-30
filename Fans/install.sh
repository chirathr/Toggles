#!/bin/zsh
# Installs the fan helper, or removes it with: Fans/install.sh --remove
# Asks for your password, because the helper runs as an administrator.
set -eu
cd "${0:a:h}/.."
name=local.toggles.fans
program=/Library/PrivilegedHelperTools/$name
job=/Library/LaunchDaemons/$name.plist

if [[ ${1:-} == --remove ]]; then
    # Stopping the helper makes it give the fans back to macOS first.
    sudo launchctl bootout system/$name 2>/dev/null || true
    sudo rm -f "$job" "$program"
    print "Removed. macOS controls the fans."
    exit
fi

./build.sh
print "\nInstalling $program and $job"
sudo launchctl bootout system/$name 2>/dev/null || true
sudo install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
# Owned by root, so that nothing without your password can change them.
sudo install -o root -g wheel -m 755 build/$name "$program"
sudo install -o root -g wheel -m 644 Fans/$name.plist "$job"
sudo codesign --verify --strict "$program"
sudo launchctl bootstrap system "$job"
rm -rf build
print "\nInstalled. Choose Cool under Fans in Toggles."
