#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .deps
cd .deps
id=ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d
hash=639a23b10272b15f87df540ecfc701a6cac16ffec3c1c4a1588ab60f663fe68a
if [[ ! -f verified.tgz ]]; then
  curl --proto '=https' -fsSL "https://codeload.github.com/groue/GRDB.swift/tar.gz/$id" -o download.partial
  echo "$hash  download.partial" | shasum -a 256 -c -
  mv download.partial verified.tgz
fi
echo "$hash  verified.tgz" | shasum -a 256 -c -
if [[ ! -d GRDB.swift ]]; then
  mkdir -p "unpack-$id"
  tar -xzf verified.tgz --strip-components=1 -C "unpack-$id"
  mv "unpack-$id" GRDB.swift
fi
