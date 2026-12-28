#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
mkdir -p build/bin .build/tmp
export TMPDIR="$PWD/.build/tmp"
read -r version buildNumber < Tools/build-version
publicKey=$(cat Tools/update-public-key)
if [[ ! "$publicKey" =~ ^[a-zA-Z0-9+/]{43}=$ ]]; then
    echo "Invalid Sparkle public key in Tools/update-public-key" >&2
    exit 1
fi
sparkle=$(mktemp -d "$TMPDIR/sparkle.XXXXXXXX")
trap 'rm -rf "$sparkle"' EXIT
./Tools/bootstrap.sh
./Tools/bootstrap-sparkle.sh "$sparkle"
TRIPTRACK_MAC_FRAMEWORKS="$sparkle" swift build -c release -j 5 --disable-local-rpath \
    -debug-info-format none -Xswiftc -file-prefix-map -Xswiftc "$PWD=."
app="$PWD/build/TripTrack-$version-$buildNumber.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources" "$out/Frameworks" "$out/Helpers"
ditto "$sparkle/Sparkle.framework" "$out/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$out/Resources/Sparkle-LICENSE.txt"
cp .deps/GRDB.swift/LICENSE "$out/Resources/GRDB-LICENSE.txt"
package_binary() {
    # SwiftPM adds a development toolchain search path even for Release executables.
    xcrun strip -S -x "$1" -o "$2"
    xcrun otool -l "$2" | sed -n 's/^ *path \(.*\.xctoolchain\/usr\/lib\/swift[^ ]*\) (offset .*$/\1/p' |
        while IFS= read -r path; do
            xcrun install_name_tool -delete_rpath "$path" "$2"
        done
    if LC_ALL=C grep -aFq -e "$PWD/" -e '/Users/' "$2"; then
        echo "Unexpected private build path in $2" >&2
        exit 1
    fi
}
package_binary .build/release/TripTrack "$out/MacOS/TripTrack"
xcrun otool -L "$out/MacOS/TripTrack" | grep -F '@rpath/Sparkle.framework/'
cp Fixtures/kansai.json "$out/Resources/"
xcrun swiftc Tools/Icon.swift -o .build/render-icon
.build/render-icon .build/TripTrack.iconset
iconutil -c icns .build/TripTrack.iconset -o "$out/Resources/TripTrack.icns"
package_binary .build/release/triptrack-cli build/bin/triptrack
codesign --force --sign - --timestamp=none build/bin/triptrack
cp build/bin/triptrack "$out/Helpers/triptrack"
if [[ -d .build/release/GRDB_GRDB.bundle ]]; then
    ditto .build/release/GRDB_GRDB.bundle "$out/Resources/GRDB_GRDB.bundle"
fi
cat >"$out/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>org.triptrack.planner</string>
<key>CFBundleExecutable</key><string>TripTrack</string>
<key>CFBundleName</key><string>TripTrack</string>
<key>CFBundleIconFile</key><string>TripTrack</string>
<key>CFBundleVersion</key><string>$buildNumber</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>SUFeedURL</key><string>https://github.com/zengxuanliu2005/triptrack/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>$publicKey</string>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUSignedFeedFailureExpirationInterval</key><integer>0</integer>
<key>SUAllowsPackageUpdates</key><false/>
</dict></plist>
PLIST
plutil -lint "$out/Info.plist"
test "$(plutil -extract CFBundleVersion raw "$out/Info.plist")" = "$buildNumber"
test "$(plutil -extract CFBundleShortVersionString raw "$out/Info.plist")" = "$version"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
shasum -a 256 "$out/MacOS/TripTrack"
build/bin/triptrack --help
