#!/bin/bash
# Build a self-contained preview. Only indexed files go into the source archive.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=${1:-build/preview}
app='build/Make macOS Yours.app'
[[ -d "$app" ]] || { echo 'Run bash build.sh first.' >&2; exit 1; }
[[ -f LICENSE && -f README.md ]] || exit 1
mkdir -p "$dir/site/downloads"
ditto website "$dir/site"
dmg="$dir/Make-macOS-Yours.dmg"
src="$dir/Make-macOS-Yours-source.zip"
bash scripts/dmg.sh "$dmg"
if [[ -n "${2:-}" ]]; then
  cp "$2" "$src"
else
  git ls-files --error-unmatch LICENSE README.md Host.swift Notch.swift build.sh website/index.html >/dev/null
  git diff --exit-code --quiet -- || { echo 'Stage your intended source changes first.' >&2; exit 1; }
  git archive --format=zip --prefix=Make-macOS-Yours/ "$(git write-tree)" > "$src"
fi
cp "$dmg" "$src" "$dir/site/downloads/"
python3 scripts/cask.py "$dmg" > "$dir/make-macos-yours.rb"
python3 - "$dir/site/index.html" <<'PY'
from pathlib import Path
import sys
page = Path(sys.argv[1])
html = page.read_text().replace('href="../README.md" data-ru="Сборка">Build instructions',
    'download href="downloads/Make-macOS-Yours.dmg" data-ru="Скачать DMG">Download DMG')
html = html.replace('href="../" data-ru="Исходный код"', 'download href="downloads/Make-macOS-Yours-source.zip" data-ru="Исходный код"')
assert html.count('href="downloads/') == 2
page.write_text(html)
PY
(cd "$dir" && shasum -a 256 Make-macOS-Yours.dmg Make-macOS-Yours-source.zip > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
