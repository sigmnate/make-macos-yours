"""Write a Homebrew cask against a specific local image or GitHub release."""
from pathlib import Path
import argparse
import hashlib
import plistlib
import re

args = argparse.ArgumentParser()
args.add_argument("image", type=Path)
args.add_argument("--repo", help="GitHub OWNER/REPOSITORY for a future public release")
options = args.parse_args()
dmg = options.image.resolve(strict=True)
if dmg.suffix != ".dmg":
    args.error("Expected a DMG file")
info = Path("build/Make macOS Yours.app/Contents/Info.plist")
version = plistlib.loads(info.read_bytes())["CFBundleShortVersionString"]
digest = hashlib.sha256(dmg.read_bytes()).hexdigest()
url = dmg.as_uri()
home = Path("website/index.html").resolve().as_uri()
if options.repo:
    if not re.fullmatch(r"[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+", options.repo):
        args.error("Invalid repository")
    home = "https://github.com/" + options.repo
    if dmg.name != f"Make-macOS-Yours-{version}.dmg":
        args.error("Wrong release image name")
    url = home + "/releases/download/v#{version}/Make-macOS-Yours-#{version}.dmg"
print(f'''cask "make-macos-yours" do
  version "{version}"
  sha256 "{digest}"

  url "{url}"
  name "Make macOS Yours"
  desc "Desktop widgets, window switcher and interactive notch"
  homepage "{home}"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Make macOS Yours.app"
end''')
