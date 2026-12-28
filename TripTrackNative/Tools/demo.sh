#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
read -r version buildNumber < Tools/build-version
app="build/TripTrack-$version-$buildNumber.app"
"$app/Contents/MacOS/TripTrack" --prepare-demo
/usr/bin/python3 Tools/stage-demo.py
if [[ "$#" -eq 0 ]]; then
  open -n "$app" --args --demo
fi
