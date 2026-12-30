"""Verify the Android policy for local chat records on both transfer paths."""
from pathlib import Path
import unittest
from xml.etree import ElementTree as ET

MAIN = Path(__file__).resolve().parents[2] / "android/app/src/main"
ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}


class ChatBackup(unittest.TestCase):
    def test_app_disables_backup_and_points_to_the_rules(self):
        app = ET.parse(MAIN / "AndroidManifest.xml").find("application")
        self.assertEqual(app.get(ANDROID + "allowBackup"), "false")
        self.assertEqual(app.get(ANDROID + "dataExtractionRules"), "@xml/data_extraction_rules")

    def test_phone_transfer_and_cloud_backup_exclude_every_storage_domain(self):
        policy = ET.parse(MAIN / "res/xml/data_extraction_rules.xml").getroot()
        self.assertEqual(policy.tag, "data-extraction-rules")
        for mode in ("cloud-backup", "device-transfer"):
            with self.subTest(mode=mode):
                section, = policy.findall(mode)
                self.assertFalse(section.findall("include"))
                excluded = {node.get("domain") for node in section.findall("exclude")
                            if node.get("path") == "."}
                self.assertEqual(excluded, DOMAINS)
