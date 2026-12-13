#!/usr/bin/env python3
"""Prepare verified local-only release assets without publishing them."""

from __future__ import annotations

import argparse
import hashlib
import html
import importlib.util
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path

script = Path(__file__).with_name("package-local-onlyswitch.py")
spec = importlib.util.spec_from_file_location("package_local_onlyswitch", script)
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ASSET_ROOT = "https://github.com/hoogrey/OnlySwitch/releases/download"
KEY_ACCOUNT = "local.OnlySwitch"
REPO = Path(__file__).resolve().parent.parent
DEFAULT_BIN = REPO / "build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin"


def validate_version(version: str, build: str) -> None:
    if not isinstance(version, str) or not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version):
        raise ValueError("Expected a stable version in major.minor.patch format.")
    if not isinstance(build, str) or not re.fullmatch(r"[1-9][0-9]*", build) or int(build) >= 2**64:
        raise ValueError("Expected a positive integer build number.")


def validate_info(info: dict) -> tuple[str, str]:
    if info.get("CFBundleIdentifier") != package.LOCAL_ID or info.get("OnlySwitchLocalMode") is not True:
        raise ValueError("App is not a Local bundle.")
    if info.get("OnlySwitchLocalAdHoc"):
        raise ValueError("Ad-hoc bundles cannot be released.")
    actual = {key: value for key, value in info.items() if key.startswith("SU")}
    expected = package.LOCAL_SPARKLE
    if actual.keys() != expected.keys() or any(
        type(actual[key]) is not type(value) or actual[key] != value for key, value in expected.items()
    ):
        raise ValueError("App has an unexpected Sparkle configuration.")
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion")
    validate_version(version, build)
    return version, build


def write_appcast(path: Path, version: str, build: str, length: int, signature: str, notes: str) -> None:
    validate_version(version, build)
    if not 0 < length <= 512 * 1024 * 1024 or not signature or not notes.strip():
        raise ValueError("Missing signature or notes, or archive outside the supported 1 byte to 512 MiB range.")
    ET.register_namespace("sparkle", SPARKLE_NS)
    spark = lambda name: f"{{{SPARKLE_NS}}}{name}"
    root = ET.Element("rss", {"version": "2.0"})
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "OnlySwitch Local Updates"
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"OnlySwitch Local {version}"
    ET.SubElement(item, spark("version")).text = build
    ET.SubElement(item, spark("shortVersionString")).text = version
    ET.SubElement(item, spark("minimumSystemVersion")).text = "14.0"
    ET.SubElement(item, "pubDate").text = format_datetime(datetime.now(timezone.utc), usegmt=True)
    # Sparkle renders embedded HTML. Escape release notes before placing them in the document.
    ET.SubElement(item, "description").text = f'<div style="white-space:pre-wrap">{html.escape(notes)}</div>'
    ET.SubElement(item, "enclosure", {
        "url": f"{ASSET_ROOT}/v{version}/OnlySwitchLocal-{version}.zip",
        spark("edSignature"): signature,
        "length": str(length),
        "type": "application/octet-stream",
    })
    ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)


def run(args: list, **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(args, check=True, **kwargs)


def verify_app(app: Path, certificate_dir: Path) -> tuple[str, str]:
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version, build = validate_info(info)
    if info.get("CFBundleExecutable") != "OnlySwitch":
        raise ValueError("Unexpected app executable.")
    executable = app / "Contents/MacOS/OnlySwitch"
    architectures = set(run(["/usr/bin/lipo", "-archs", executable], capture_output=True, text=True).stdout.split())
    if architectures != {"arm64", "x86_64"}:
        raise ValueError("App executable must contain arm64 and x86_64.")
    requirement = f'identifier "{package.LOCAL_ID}" and certificate leaf = H"{package.PINNED_CERT_SHA1}"'
    run(["/usr/bin/codesign", "--verify", "--deep", "--strict", "--all-architectures", f"-R={requirement}", app])
    prefix = certificate_dir / "certificate"
    run(["/usr/bin/codesign", "-d", f"--extract-certificates={prefix}", app])
    if hashlib.sha256((certificate_dir / "certificate0").read_bytes()).hexdigest().upper() != package.PINNED_CERT_SHA256:
        raise ValueError("App certificate does not match the pinned certificate.")
    return version, build


def prepare(app: Path, output: Path, notes: str, tools: Path) -> None:
    app = app.resolve(strict=True)
    output = output.absolute()
    if app.name != package.APP_NAME or output.resolve().is_relative_to(app):
        raise ValueError("Expected Only Switch Local.app and an output outside the app.")
    if output.exists() or output.is_symlink():
        raise FileExistsError(f"Output already exists: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    generate_keys = tools / "generate_keys"
    sign_update = tools / "sign_update"
    public_key = run([generate_keys, "--account", KEY_ACCOUNT, "-p"], capture_output=True, text=True).stdout.strip()
    if public_key != package.LOCAL_SPARKLE["SUPublicEDKey"]:
        raise ValueError("Sparkle key does not match the Local public key.")
    with tempfile.TemporaryDirectory(prefix=".onlyswitch-release-", dir=output.parent) as temp:
        temp_path = Path(temp)
        cert_dir = temp_path / "cert"
        cert_dir.mkdir()
        version, build = verify_app(app, cert_dir)
        assets = temp_path / "assets"
        assets.mkdir()
        zip_path = assets / f"OnlySwitchLocal-{version}.zip"
        dmg_path = assets / f"OnlySwitchLocal-{version}.dmg"
        run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app, zip_path])
        unpack = temp_path / "unpacked"
        unpack.mkdir()
        run(["/usr/bin/ditto", "-x", "-k", zip_path, unpack])
        if verify_app(unpack / package.APP_NAME, cert_dir) != (version, build):
            raise ValueError("ZIP app version differs from source.")
        dmg_stage = temp_path / "dmg-stage"
        dmg_stage.mkdir()
        run(["/usr/bin/ditto", app, dmg_stage / package.APP_NAME])
        (dmg_stage / "Applications").symlink_to("/Applications")
        run(["/usr/bin/hdiutil", "create", "-quiet", "-volname", f"Only Switch Local {version}",
             "-srcfolder", dmg_stage, "-format", "UDZO", "-fs", "HFS+", dmg_path])
        run(["/usr/bin/hdiutil", "verify", "-quiet", dmg_path])
        mount = temp_path / "mount"
        mount.mkdir()
        run(["/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-quiet", "-mountpoint", mount, dmg_path])
        try:
            if verify_app(mount / package.APP_NAME, cert_dir) != (version, build):
                raise ValueError("DMG app version differs from source.")
        finally:
            run(["/usr/bin/hdiutil", "detach", "-quiet", mount])
        signature = run([sign_update, "--account", KEY_ACCOUNT, "-p", zip_path], capture_output=True, text=True).stdout.strip()
        run([sign_update, "--account", KEY_ACCOUNT, "--verify", zip_path, signature])
        appcast = assets / "appcast.xml"
        write_appcast(appcast, version, build, zip_path.stat().st_size, signature, notes)
        run([sign_update, "--account", KEY_ACCOUNT, appcast])
        run([sign_update, "--account", KEY_ACCOUNT, "--verify", appcast])
        sums = []
        for asset in (zip_path, dmg_path, appcast):
            digest = sha256(asset)
            sums.append(f"{digest}  {asset.name}\n")
        (assets / "SHA256SUMS.txt").write_text("".join(sums), encoding="utf-8")
        package.publish_bundle(assets, output)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True, help="Signed Only Switch Local.app")
    parser.add_argument("--output", type=Path, required=True, help="New directory for prepared assets")
    parser.add_argument("--notes", type=Path, required=True, help="UTF-8 release notes embedded into the signed appcast")
    parser.add_argument("--sparkle-bin", type=Path, default=DEFAULT_BIN, help="Sparkle 2.10.0 bin directory")
    args = parser.parse_args()
    try:
        notes = args.notes.read_text(encoding="utf-8")
        if not notes.strip():
            raise ValueError("Release notes must not be empty.")
        prepare(args.app, args.output, notes, args.sparkle_bin)
    except (OSError, ValueError, subprocess.CalledProcessError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print(args.output)


if __name__ == "__main__":
    main()
