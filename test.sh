#!/bin/zsh -f
set -eu
umask 077
cd -- "${0:A:h}"

[[ "$(uname -m)" == arm64 ]] || { echo 'Run tests on Apple Silicon.' >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/pi-menu-monitor.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

./build.sh "$work/app"
contents="$work/app/Pi Menu Monitor.app/Contents"
cli="$contents/MacOS/PiMenuMonitor"
fixture="$contents/Resources/pi-stats.v1.json"
cmp Tests/Fixtures/pi-stats.v1.json "$fixture"
icon=$(/usr/bin/plutil -extract CFBundleIconFile raw "$contents/Info.plist")
/usr/bin/iconutil -c iconset "$contents/Resources/$icon" -o "$work/check.iconset"
for size in 16 32 128 256 512; do
    for suffix in '' '@2x'; do
        [[ -s "$work/check.iconset/icon_${size}x${size}${suffix}.png" ]] || {
            echo "Missing icon size ${size}${suffix}" >&2
            exit 1
        }
    done
done
echo 'All 10 app icon sizes passed'
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")
[[ "$("$cli" --check-version)" == "Pi Menu Monitor $version" ]] || {
    echo 'Version differs from the app bundle.' >&2
    exit 1
}
[[ "$("$cli" --check-json < "$fixture")" == 'CPU 32% · GPU 0% · RAM 19% · SD 31% · TEMP 59°' ]] || {
    echo 'Unexpected metrics for the bundled demo.' >&2
    exit 1
}
if "$cli" --check-json <<< '{}' 2>/dev/null; then
    echo 'Accepted an invalid snapshot.' >&2
    exit 1
else
    [[ $? == 1 ]] || { echo 'Unexpected failure decoding invalid input.' >&2; exit 1; }
fi
echo 'Bundle and CLI checks passed'

swiftc -parse-as-library Sources/PiStats.swift Tests/PiStatsTests.swift -o "$work/PiStatsTests"
"$work/PiStatsTests"
swiftc -parse-as-library Sources/PanelLayout.swift Tests/PanelLayoutTests.swift -o "$work/PanelLayoutTests"
"$work/PanelLayoutTests"
swiftc -parse-as-library Sources/ShutdownSSH.swift Tests/ShutdownSSHTests.swift -o "$work/ShutdownSSHTests"
"$work/ShutdownSSHTests"
for suite in MonitorStoreTests ShutdownFlowTests; do
    swiftc -parse-as-library Sources/PiStats.swift Sources/ShutdownSSH.swift Sources/MonitorStore.swift "Tests/$suite.swift" -o "$work/$suite"
    "$work/$suite"
done
