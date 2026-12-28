#!/bin/bash
# Extract only the runtime framework and its license from a pinned upstream release.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
archive="Sparkle-$version.tar.xz"
hash=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
dest="$1"
mkdir -p .deps
if [[ ! -f ".deps/$archive" ]]; then
    curl --proto '=https' --proto-redir '=https' -fsSL \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/$archive" -o "$dest/$archive"
    echo "$hash  $dest/$archive" | shasum -a 256 -c -
    mv "$dest/$archive" ".deps/$archive"
fi
echo "$hash  .deps/$archive" | shasum -a 256 -c -
tar -xJf ".deps/$archive" -C "$dest" ./Sparkle.framework ./LICENSE
codesign --verify --deep --strict "$dest/Sparkle.framework"
