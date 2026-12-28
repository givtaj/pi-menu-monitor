#!/bin/zsh -f
set -eu
umask 077
cd -- "${0:A:h}"

if (( $# > 1 )) || [[ $# == 1 && ( "$1" != /* || -e "$1" || -L "$1" ) ]]; then
    echo 'Usage: ./build.sh [new-absolute-directory]' >&2
    exit 1
fi
space=$(/bin/df -k /System/Volumes/Data | /usr/bin/awk 'NR==2 {print $4}')
[[ "$space" -ge 6291456 ]] || { echo 'Build requires 6 GiB of free space.' >&2; exit 1; }
/usr/bin/plutil -lint Info.plist
minimum=$(/usr/bin/plutil -extract LSMinimumSystemVersion raw Info.plist)

# Create the destination exclusively, even if another build starts at the same time.
if (( $# == 0 )); then
    mkdir -p build
    out=$(mktemp -d "$PWD/build/candidate-XXXXXXXX")
else
    out="$1"
    mkdir -p "${out:h}"
    mkdir "$out"
fi
app="$out/Pi Menu Monitor.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Tests/Fixtures/pi-stats.v1.json "$app/Contents/Resources/pi-stats.v1.json"
swiftc -swift-version 5 -target "arm64-apple-macosx$minimum" -parse-as-library -O \
    -framework SwiftUI -framework AppKit Sources/*.swift -o "$app/Contents/MacOS/PiMenuMonitor"
/usr/bin/codesign --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
"$app/Contents/MacOS/PiMenuMonitor" --check-version
printf '%s\n' "$app"
