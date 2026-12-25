#!/bin/bash
# Build the upstream MediaRemoteAdapter framework from a pinned source archive.
# The host embeds the adapter without linking it. The caller signs the framework.
set -euo pipefail
[[ $# == 1 && -d "$1/Contents" ]] || { echo 'Usage: bash scripts/media.sh STAGED_APP' >&2; exit 2; }
app=$(cd "$1" && pwd -P)
cd "$(dirname "$0")/.."
mkdir -p build
python3 - "$app" <<'PY'
import hashlib
from pathlib import Path
import plistlib
import shutil
from subprocess import run
import sys
import tempfile

version = "0.9.1"
digest = "f8f5e10fe179740d33fe5f70742e8fd042a2879241877e750be6c74c13a0e385"
url = f"https://codeload.github.com/ungive/mediaremote-adapter/tar.gz/refs/tags/v{version}"
archive = Path("build") / f"mediaremote-adapter-{version}.tar.gz"
contents = Path(sys.argv[1]) / "Contents"
resources = contents / "Resources"
name = "MediaRemoteAdapter"
target = contents / "Frameworks" / f"{name}.framework"
if target.exists() or target.is_symlink():
    raise SystemExit("Expected a clean staging app. The media framework already exists.")

with tempfile.TemporaryDirectory(dir="build", prefix="media.") as staging:
    work = Path(staging).resolve()
    source = archive if archive.is_file() else work / "download.tar.gz"
    if source != archive:
        run(["/usr/bin/curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
             "--retry", "2", "--output", source, url], check=True)
    verified = source.read_bytes()
    if hashlib.sha256(verified).hexdigest() != digest:
        raise SystemExit(f"Invalid MediaRemoteAdapter archive. Check {archive} before retrying.")
    if source != archive:
        source.replace(archive)
    run(["/usr/bin/tar", "-xzf", "-", "-C", work], input=verified, check=True)
    root = work / f"mediaremote-adapter-{version}"

    # Equivalent of the upstream CMake framework target, excluding its standalone test client.
    framework = work / target.name
    release = framework / "Versions/A"
    (release / "Resources").mkdir(parents=True)
    files = [f for folder in ("adapter", "private", "utility")
             for f in sorted((root / "src" / folder).glob("*.m"))]
    run(["/usr/bin/xcrun", "--sdk", "macosx", "clang", "-dynamiclib", "-O2",
         "-arch", "arm64", "-arch", "x86_64", "-mmacosx-version-min=14.0",
         "-fobjc-arc", "-fvisibility=default", "-Iinclude", "-Isrc", *files,
         "-framework", "Foundation", "-framework", "AppKit",
         "-framework", "UniformTypeIdentifiers",
         "-install_name", f"@rpath/{target.name}/Versions/A/{name}", "-o", release / name],
        cwd=root, check=True)
    # Upstream CMakeLists.txt versions the framework separately from the release tag.
    info = dict(CFBundleExecutable=name, CFBundleName=name, CFBundlePackageType="FMWK",
                CFBundleIdentifier=f"com.vandenbe.{name}", CFBundleInfoDictionaryVersion="6.0",
                CFBundleVersion="0.1.0", CFBundleShortVersionString="0.1")
    (release / "Resources/Info.plist").write_bytes(plistlib.dumps(info))
    (framework / "Versions/Current").symlink_to("A")
    for member in (name, "Resources"):
        (framework / member).symlink_to("Versions/Current/" + member)

    resources.mkdir(exist_ok=True)
    target.parent.mkdir(exist_ok=True)
    shutil.copyfile(root / "bin/mediaremote-adapter.pl", resources / "mediaremote-adapter.pl")
    shutil.copyfile(root / "LICENSE", resources / "MEDIAREMOTE-LICENSE.txt")
    shutil.move(framework, target)
PY
