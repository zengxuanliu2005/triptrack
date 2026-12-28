#!/bin/bash
# CPU-only simulator and iPhoneOS packaging. Signing stays with the owner's installer.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export TMPDIR="$PWD/.build/tmp"
mkdir -p "$TMPDIR"
sdk=iphoneos; target=arm64-apple-ios17.0; product=arm64-apple-ios; platform=iPhoneOS
if [[ "${1:-}" = simulator ]];then
 sdk=iphonesimulator; target=arm64-apple-ios17.0-simulator; product=arm64-apple-ios-simulator; platform=iPhoneSimulator
fi
read -r version buildNumber < Tools/build-version
publicKey=$(cat Tools/update-public-key)
[[ "$publicKey" =~ ^[a-zA-Z0-9+/]{43}=$ ]] || { echo "Invalid update public key" >&2; exit 1; }
./Tools/bootstrap.sh
dir="$PWD/build/Phone-$version-$buildNumber-$sdk"
app="$dir/Payload/TripTrack.app"
mkdir -p "$app"
sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
scratch=.build/ios
if [[ "$sdk" == iphonesimulator ]];then scratch=.build/ios-sim;fi
swift build --scratch-path "$scratch" --sdk "$sysroot" --triple "$target" --target TripCore -c release -j 5 \
    -debug-info-format none -Xswiftc -file-prefix-map -Xswiftc "$PWD=."
objs="$scratch/$product/release"
xcrun --sdk "$sdk" swiftc -target "$target" -sdk "$sysroot" -Osize -whole-module-optimization -parse-as-library -swift-version 5 -package-name triptracknative -module-name TripTrackPhone -module-cache-path "$PWD/.build/modules" -I "$objs/Modules" -I .deps/GRDB.swift/Sources/GRDBSQLite Mobile/*.swift Sources/Planner/Journey/*.swift "$objs"/{GRDB,TripCore}.build/*.o -Xlinker -dead_strip -lsqlite3 -o "$app/TripTrack"
ditto "$objs/GRDB_GRDB.bundle" "$app/GRDB_GRDB.bundle"
cp .deps/GRDB.swift/LICENSE "$app/GRDB-LICENSE.txt"
if [[ "$sdk" == iphoneos ]];then
    xcrun strip -S -x "$app/TripTrack"
    if LC_ALL=C grep -aFq -e "$PWD/" -e '/Users/' "$app/TripTrack"; then
        echo 'Unexpected personal path in iPhone executable' >&2
        exit 1
    fi
fi
cp Fixtures/kansai.json "$app/"
xcrun --sdk macosx swiftc -module-cache-path .build/modules Tools/Icon.swift -o .build/phone-icon
.build/phone-icon "$app" --phone
cat > "$app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.triptrack.mobile</string>
<key>CFBundleExecutable</key><string>TripTrack</string>
<key>CFBundleName</key><string>TripTrack</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>CFBundleIcons</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>Icon60</string><string>Icon40</string><string>Icon29</string><string>Icon20</string></array></dict></dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$buildNumber</string>
<key>TTUpdatePublicKey</key><string>$publicKey</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleSupportedPlatforms</key><array><string>$platform</string></array>
<key>MinimumOSVersion</key><string>17.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>LSApplicationQueriesSchemes</key><array><string>iosamap</string></array>
<key>UILaunchScreen</key><dict/>
</dict></plist>
EOF
plutil -lint "$app/Info.plist"
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$buildNumber"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")" = "$version"
for size in 20 29 40 60; do
    for scale in 2 3; do
        file="$app/Icon$size@${scale}x.png"
        test "$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')" = "$((size*scale))"
    done
done
xcrun vtool -show-build "$app/TripTrack" | grep 'platform IOS'
lipo "$app/TripTrack" -verify_arch arm64
if [[ "$sdk" == iphoneos ]];then
 ipa="$PWD/build/TripTrack-$version-$buildNumber.ipa"
 ditto -c -k --norsrc --keepParent "$dir/Payload" "$ipa"
 unzip -tq "$ipa"
 shasum -a 256 "$ipa"
 stat -f '%N %z bytes' "$ipa"
else
 codesign -f -s - --timestamp=none "$app"
fi
