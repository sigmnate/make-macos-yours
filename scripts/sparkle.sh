#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
file=build/Sparkle-2.11.1.tar.xz
if [[ ! -f "$file" ]]; then
  curl -fLSs --proto '=https' --proto-redir '=https' --retry 2 --output "$file.tmp" \
    https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz
  mv "$file.tmp" "$file"
fi
echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $file" | shasum -a 256 --check
mkdir -p build/Sparkle
tar -xf "$file" -C build/Sparkle
