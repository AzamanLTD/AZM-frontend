"""Verify the Android policy for local chat records on both transfer paths."""
from pathlib import Path
import unittest
from xml.etree import ElementTree as ET

from tool.ci.check_chat_backup import verify

MAIN = Path(__file__).resolve().parents[2] / "android/app/src/main"
ANDROID = "{http://schemas.android.com/apk/res/android}"
DOMAINS = {
    "root", "file", "database", "sharedpref", "external",
    "device_root", "device_file", "device_database", "device_sharedpref",
}


class ChatBackup(unittest.TestCase):
    def test_history_channel_uses_a_fixed_directory_outside_backups(self):
        source = (MAIN / "kotlin/com/azaman/app/MainActivity.kt").read_text(encoding="utf-8")
        self.assertIn('"chatHistoryDirectory" -> chatHistoryDirectory(result)', source)
        self.assertIn("val root = app.noBackupFilesDir.canonicalFile", source)
        self.assertIn('val folder = File(root, "chat_history")', source)
        self.assertIn("folder.canonicalFile == folder", source)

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


class CompiledChatBackup(unittest.TestCase):
    manifest = """N: android=http://schemas.android.com/apk/res/android
  E: manifest (line=1)
    E: application (line=19)
      A: http://schemas.android.com/apk/res/android:allowBackup(0x01010280)=false
      A: http://schemas.android.com/apk/res/android:dataExtractionRules(0x0101063e)=@0x7f130000"""
    resources = """    resource 0x7f130000 xml/data_extraction_rules
        () (file) res/4j.xml type=XML
        Flag disabled values:
    resource 0x7f130001 xml/other
        () (file) res/other.xml type=XML"""

    @staticmethod
    def rules():
        lines = ["E: data-extraction-rules (line=1)"]
        for mode in ("cloud-backup", "device-transfer"):
            lines.append(f"    E: {mode} (line=2)")
            for domain in sorted(DOMAINS):
                lines += ["        E: exclude (line=3)",
                          f'          A: domain="{domain}" (Raw: "{domain}")',
                          '          A: path="." (Raw: ".")']
        return "\n".join(lines)

    def test_reads_the_application_reference_after_resource_shrinking(self):
        verify(self.manifest, self.resources, {"res/4j.xml": self.rules()}.__getitem__)

    def test_fails_on_missing_or_enabled_application_backup_setting(self):
        for bad in ("true", "unknown", ""):
            with self.subTest(value=bad), self.assertRaises(ValueError):
                verify(self.manifest.replace("false", bad), self.resources, lambda _: self.rules())

    def test_does_not_pick_an_unreferenced_policy(self):
        with self.assertRaises(ValueError):
            verify(self.manifest.replace("@0x7f130000", "@0x7f130002"),
                   self.resources, lambda _: self.rules())

    def test_checks_both_paths_even_when_the_source_file_is_correct(self):
        for bad in (self.rules().replace('path="."', 'path="subset"', 1),
                    self.rules().replace("device-transfer", "cloud-backup"),
                    self.rules() + "\n        E: include (line=10)"):
            with self.assertRaises(ValueError):
                verify(self.manifest, self.resources, lambda _: bad)

    def test_checks_configuration_specific_rules_as_well_as_the_default(self):
        extra = self.resources.replace("Flag disabled values:", "(v35) (file) res/other.xml type=XML")
        with self.assertRaises(ValueError):
            verify(self.manifest, extra,
                   lambda path: self.rules() if path == "res/4j.xml" else "")
