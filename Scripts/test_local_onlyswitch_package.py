import hashlib
import importlib.util
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path


script = Path(__file__).with_name("package-local-onlyswitch.py")
spec = importlib.util.spec_from_file_location("package_local_onlyswitch", script)
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)


class PrepareBundleTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.source = Path(temp.name) / "OnlySwitch.app"
        self.destination = Path(temp.name) / "Only Switch Local.app"
        self.contents = self.source / "Contents"
        self.contents.mkdir(parents=True)
        info = {
            "CFBundleIdentifier": "com.jacklandrin.OnlySwitch",
            "CFBundleExecutable": "OnlySwitch",
            "CFBundleName": "OnlySwitch",
            "CFBundleDisplayName": "Only Switch",
            "AppIdentifierPrefix": "TESTTEAM.",
            "NSMicrophoneUsageDescription": "Recognize Skywalk speech on this Mac",
            "CFBundleURLTypes": [{
                "CFBundleURLName": "jacklandrin.OnlySwitch",
                "CFBundleURLSchemes": ["onlyswitch"],
            }],
            "SUFeedURL": "https://example.invalid/appcast.xml",
            "SUEnableAutomaticChecks": False,
            "SUPublicEDKey": "fixture",
        }
        self.localized = Path("Resources/en.lproj/InfoPlist.strings")
        self.framework = Path("Frameworks/Sparkle.framework/Versions/B")
        self.removed = [
            Path("PlugIns/OnlyWidgetExtension.appex/Contents/Info.plist"),
            Path("MacOS/OnlySwitchPrivilegedHelper"),
            Path("Library/LaunchDaemons/com.jacklandrin.OnlySwitch.PrivilegedHelper.plist"),
            Path("Library/LoginItems/LaunchAtLoginHelper.app/Contents/MacOS/LaunchAtLoginHelper"),
        ]
        files = {
            Path("Info.plist"): plistlib.dumps(info),
            Path("MacOS/OnlySwitch"): b"fixture executable",
            self.framework / "Sparkle": b"framework",
            self.framework / "Updater.app/Contents/MacOS/Updater": b"nested updater",
            self.localized: plistlib.dumps({
                "CFBundleDisplayName": "Official localized name",
                "CFBundleName": "Official localized bundle name",
                "NSScreenCaptureUsageDescription": "Capture permission",
                "NSMicrophoneUsageDescription": "Microphone permission",
            }, fmt=plistlib.FMT_BINARY),
        }
        files.update({path: b"official component" for path in self.removed})
        for path, data in files.items():
            target = self.contents / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        self.original_files = files

    def test_prepares_independent_copy(self):
        package.prepare_bundle(self.source, self.destination)
        contents = self.destination / "Contents"
        info = plistlib.loads((contents / "Info.plist").read_bytes())
        self.assertEqual(info["CFBundleIdentifier"], "local.OnlySwitch")
        self.assertIs(info["OnlySwitchLocalMode"], True)
        self.assertEqual(info["CFBundleName"], "OnlySwitchLocal")
        self.assertEqual(info["CFBundleDisplayName"], "Only Switch Local")
        self.assertFalse(info.get("AppIdentifierPrefix"))
        self.assertEqual(info["NSMicrophoneUsageDescription"], "Recognize Skywalk speech on this Mac")
        schemes = [scheme for entry in info["CFBundleURLTypes"] for scheme in entry["CFBundleURLSchemes"]]
        self.assertEqual(schemes, ["onlyswitch-local"])
        self.assertEqual({key: value for key, value in info.items() if key.startswith("SU")}, {
            "SUFeedURL": "https://github.com/hoogrey/OnlySwitch/releases/latest/download/appcast.xml",
            "SUPublicEDKey": "vlMvboLb/Y/tk2A2sjDd2iHrJsbAqa8yJ3a2sGsgrLI=",
            "SURequireSignedFeed": True,
            "SUVerifyUpdateBeforeExtraction": True,
            "SUSignedFeedFailureExpirationInterval": 0,
            "SUEnableAutomaticChecks": False,
            "SUAllowsAutomaticUpdates": False,
            "SUAutomaticallyUpdate": False,
        })
        self.assertNotIn("OnlySwitchLocalAdHoc", info)

        localized_xml = subprocess.check_output(
            ["/usr/bin/plutil", "-convert", "xml1", "-o", "-", str(contents / self.localized)]
        )
        localized = plistlib.loads(localized_xml)
        for key in ("CFBundleName", "CFBundleDisplayName"):
            self.assertEqual(localized.get(key, info[key]), info[key])
        self.assertEqual(localized["NSScreenCaptureUsageDescription"], "Capture permission")
        self.assertEqual(localized["NSMicrophoneUsageDescription"], "Microphone permission")
        self.assertFalse((contents / "PlugIns").exists())
        for path in self.removed:
            self.assertFalse((contents / path).exists(), path)
        for path in self.original_files:
            if path == Path("MacOS/OnlySwitch") or self.framework in path.parents:
                self.assertEqual((contents / path).read_bytes(), self.original_files[path])

        source_files = {
            path.relative_to(self.contents): path.read_bytes()
            for path in self.contents.rglob("*") if path.is_file()
        }
        self.assertEqual(source_files, self.original_files)

    def test_ad_hoc_has_no_update_configuration(self):
        package.prepare_bundle(self.source, self.destination, ad_hoc=True)
        info = plistlib.loads((self.destination / "Contents/Info.plist").read_bytes())
        self.assertTrue(info["OnlySwitchLocalAdHoc"])
        self.assertFalse(any(key.startswith("SU") for key in info))

    def test_refuses_to_overwrite_existing_destination(self):
        self.destination.mkdir()
        sentinel = self.destination / "user-edits"
        sentinel.write_bytes(b"existing")
        with self.assertRaises(FileExistsError):
            package.prepare_bundle(self.source, self.destination)
        self.assertEqual(list(self.destination.iterdir()), [sentinel])
        self.assertEqual(sentinel.read_bytes(), b"existing")


class SigningTests(unittest.TestCase):
    def test_pinned_signing_uses_same_identity_and_verifies(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory)
            app = staging / "Only Switch Local.app"
            leaf = b"certificate fixture"
            with patch.object(package, "PINNED_CERT_SHA256", hashlib.sha256(leaf).hexdigest()), \
                 patch.object(package.subprocess, "run") as run:
                def command(args, **kwargs):
                    if f"--extract-certificates={staging / 'leaf'}" in args:
                        (staging / "leaf0").write_bytes(leaf)
                    return subprocess.CompletedProcess(args, 0, stdout=b"")
                run.side_effect = command
                package.sign_bundle(app, staging)
                commands = [list(c.args[0]) for c in run.call_args_list]
                signed = [c for c in commands if "--sign" in c]
                self.assertEqual(len(signed), 6)
                self.assertTrue(all(c[c.index("--sign") + 1] == package.PINNED_CERT_SHA1 for c in signed))
                self.assertFalse(any("--requirements" in c for c in signed))
                entitlements = plistlib.loads((staging / "local-entitlements.plist").read_bytes())
                self.assertIs(entitlements["com.apple.security.device.audio-input"], True)
                self.assertNotIn("com.apple.security.application-groups", entitlements)
                self.assertNotIn("keychain-access-groups", entitlements)
                self.assertTrue(any("--deep" in c and "--strict" in c for c in commands))
                expected = f'-R=identifier "local.OnlySwitch" and certificate leaf = H"{package.PINNED_CERT_SHA1}"'
                self.assertTrue(any(expected in c for c in commands))

    def test_unexpected_certificate_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory)
            with patch.object(package.subprocess, "run") as run:
                def command(args, **kwargs):
                    if f"--extract-certificates={staging / 'leaf'}" in args:
                        (staging / "leaf0").write_bytes(b"unexpected")
                    return subprocess.CompletedProcess(args, 0, stdout=b"")
                run.side_effect = command
                with self.assertRaisesRegex(ValueError, "certificate"):
                    package.sign_bundle(staging / "fixture.app", staging)

    def test_ad_hoc_is_explicit_and_has_no_certificate_requirement(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory)
            with patch.object(package.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout=b"")) as run:
                package.sign_bundle(staging / "fixture.app", staging, ad_hoc=True)
                commands = [list(c.args[0]) for c in run.call_args_list]
                self.assertTrue(all(c[c.index("--sign") + 1] == "-" for c in commands if "--sign" in c))
                self.assertFalse(any(any(str(arg).startswith("-R") for arg in c) or "--requirements" in c for c in commands))

    def test_failed_signature_never_publishes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "source.app"
            source.mkdir()
            output = root / "result.app"
            argv = ["package", "--source", str(source), "--output", str(output)]
            with patch.object(sys, "argv", argv), \
                 patch.object(package, "prepare_bundle", side_effect=lambda src, dst, **kwargs: dst.mkdir()), \
                 patch.object(package, "sign_bundle", side_effect=ValueError("certificate mismatch")), \
                 patch.object(package, "publish_bundle") as publish:
                with self.assertRaises(SystemExit):
                    package.main()
                publish.assert_not_called()
                self.assertFalse(output.exists())

    def test_signing_failure_propagates(self):
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(package.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "codesign")):
                with self.assertRaises(subprocess.CalledProcessError):
                    package.sign_bundle(Path(directory) / "fixture.app", Path(directory))

if __name__ == "__main__":
    unittest.main()
