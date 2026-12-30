#!/bin/zsh
# Draws the panel with made-up data, in light and dark. Needs someone logged in at the screen, so build.sh doesn't run it.
#   Tests/pictures.sh <folder>                                  saves the pictures there
#   Tests/pictures.sh --compare <reference folder> <folder>     also names each picture that differs, and then fails
set -eu
reference=
if [[ ${1-} == --compare && $# == 3 ]]; then reference=${2:a}; shift 2; fi
[[ $# == 1 && $1 != -* ]] || { print -u2 "Usage: Tests/pictures.sh [--compare <reference folder>] <folder>"; exit 2 }
folder=${1:a}
[[ $folder != $reference ]] || { print -u2 "The two folders must be different"; exit 2 }
cd "${0:a:h}/.."
mkdir -p "$folder"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A copy of the app's code, without its start, in which the pictures may fill in everything.
find Sources -name '*.swift' ! -name main.swift -exec cp {} "$work" \;
perl -pi -e 's/\bprivate\(set\) //g' "$work"/*.swift
mkdir "$work/pictures"
cp Tests/Panel/main.swift Tests/Fakes.swift "$work/pictures"
xcrun swiftc -enable-upcoming-feature IsolatedDefaultValues -warnings-as-errors -target "$(uname -m)-apple-macos15.0" "$work"/*.swift "$work"/pictures/*.swift -o "$work/toggles-pictures"

# The same language, clock and accent colour on every Mac.
"$work/toggles-pictures" "$folder" "$reference" -AppleLanguages '(en)' -AppleLocale en_GB -AppleICUForce24HourTime 1 -AppleAccentColor 4
