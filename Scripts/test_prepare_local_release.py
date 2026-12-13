import importlib.util
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

script = Path(__file__).with_name("prepare-local-release.py")
spec = importlib.util.spec_from_file_location("prepare_local_release", script)
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class AppcastTests(unittest.TestCase):
    def test_feed_uses_versioned_fixed_asset_and_escaped_notes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            release.write_appcast(path, "3.11.0", "342", 123, "signed-value", "Fix <error> & retry")
            item = ET.parse(path).getroot().find("./channel/item")
            ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
            self.assertEqual(item.findtext(ns + "version"), "342")
            self.assertEqual(item.findtext(ns + "shortVersionString"), "3.11.0")
            self.assertEqual(item.findtext(ns + "minimumSystemVersion"), "14.0")
            enclosure = item.find("enclosure")
            self.assertEqual(enclosure.get("url"), "https://github.com/hoogrey/OnlySwitch/releases/download/v3.11.0/OnlySwitchLocal-3.11.0.zip")
            self.assertEqual(enclosure.get(ns + "edSignature"), "signed-value")
            self.assertEqual(enclosure.get("length"), "123")
            self.assertIn("&lt;error&gt; &amp; retry", item.findtext("description"))

    def test_version_and_build_reject_untrusted_values(self):
        for version, build in [("3.11.0/../bad", "342"), ("v3.11.0", "342"), ("3.11.0", "-1"), ("3.11.0", "0"), ("3.11.0", str(2**64))]:
            with self.subTest(version=version, build=build), self.assertRaises(ValueError):
                release.validate_version(version, build)

    def test_rejects_ad_hoc_or_untrusted_update_configuration(self):
        valid = {"CFBundleIdentifier": "local.OnlySwitch", "OnlySwitchLocalMode": True, "CFBundleShortVersionString": "3.11.0",
                 "CFBundleVersion": "342", **release.package.LOCAL_SPARKLE}
        self.assertEqual(release.validate_info(valid), ("3.11.0", "342"))
        for changed in [{"OnlySwitchLocalAdHoc": True}, {"SUFeedURL": "https://evil.invalid/feed"},
                        {"SURequireSignedFeed": False}, {"CFBundleIdentifier": "official"}]:
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                release.validate_info({**valid, **changed})


if __name__ == "__main__":
    unittest.main()
