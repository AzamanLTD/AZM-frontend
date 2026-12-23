"""Runs ios/scripts/firebase_config.sh against a stand-in for PlistBuddy.

    python3 tool/ci/test_ios_firebase_config.py

Needs only Python and a POSIX sh, so it runs without Xcode. Every value below
is a placeholder. It does not replace a real Xcode archive.
"""

import base64
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "ios" / "scripts" / "firebase_config.sh"

# The subset of PlistBuddy the script uses: Print, Add, Set, Delete.
FAKE_PLIST_BUDDY = r"""
import plistlib, sys

_, command, path = sys.argv[1:]
verb, key, *rest = command.split(" ")
with open(path, "rb") as handle:
    document = plistlib.load(handle)
parts = key.strip(":").split(":")
try:
    node = document
    for part in parts[:-1]:
        node = node[int(part)] if isinstance(node, list) else node[part]
    last = int(parts[-1]) if isinstance(node, list) else parts[-1]
    if verb == "Print":
        print(node[last])
        sys.exit(0)
    if verb == "Delete":
        del node[last]
    elif verb == "Set":
        node[last]
        node[last] = rest[0]
    elif verb == "Add":
        kind = rest[0]
        item = {"dict": {}, "array": []}.get(kind, " ".join(rest[1:]))
        if isinstance(node, list):
            node.insert(last, item)
        elif last in node:
            sys.exit(1)
        else:
            node[last] = item
except (KeyError, IndexError):
    sys.exit(1)
with open(path, "wb") as handle:
    plistlib.dump(document, handle)
"""

CONFIG = {
    "BUNDLE_ID": "com.azaman.app",
    "PROJECT_ID": "azaman-app",
    "API_KEY": "placeholder-key",
    "GOOGLE_APP_ID": "placeholder-app",
    "GCM_SENDER_ID": "000000000000",
    "CLIENT_ID": "placeholder.apps.googleusercontent.com",
    "REVERSED_CLIENT_ID": "com.googleusercontent.apps.placeholder",
}

BASE_URL_TYPES = [
    {"CFBundleURLName": "com.azaman.app", "CFBundleURLSchemes": ["azaman"]}
]


class FirebaseConfigScriptTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        (self.tmp / "src" / "Runner").mkdir(parents=True)
        (self.tmp / "out" / "Runner.app").mkdir(parents=True)
        self.app_plist = self.tmp / "out" / "Runner.app" / "Info.plist"
        self.bundled = self.app_plist.with_name("GoogleService-Info.plist")
        self.source = self.tmp / "src" / "Runner" / "GoogleService-Info.plist"
        self._dump(self.app_plist, {"CFBundleURLTypes": BASE_URL_TYPES})
        fake = self.tmp / "plist_buddy.py"
        fake.write_text(FAKE_PLIST_BUDDY, encoding="utf-8")
        self.buddy = self.tmp / "plist_buddy"
        self.buddy.write_bytes(
            '#!/bin/sh\nexec "{}" -I "{}" "$@"\n'.format(
                Path(sys.executable).as_posix(), fake.as_posix()
            ).encode("utf-8")
        )
        self.buddy.chmod(0o755)

    def _dump(self, path, data):
        with open(path, "wb") as handle:
            plistlib.dump(data, handle)

    def _load(self, path):
        with open(path, "rb") as handle:
            return plistlib.load(handle)

    def _run(self, configuration="Release", defines=()):
        env = dict(
            os.environ,
            PLIST_BUDDY=self.buddy.as_posix(),
            SRCROOT=(self.tmp / "src").as_posix(),
            TARGET_BUILD_DIR=(self.tmp / "out").as_posix(),
            INFOPLIST_PATH="Runner.app/Info.plist",
            UNLOCALIZED_RESOURCES_FOLDER_PATH="Runner.app",
            PRODUCT_BUNDLE_IDENTIFIER="com.azaman.app",
            CONFIGURATION=configuration,
            DART_DEFINES=",".join(
                base64.b64encode(define.encode()).decode() for define in defines
            ),
        )
        return subprocess.run(
            [shutil.which("sh"), SCRIPT.as_posix()],
            env=env,
            capture_output=True,
            text=True,
        )

    def test_maps_key_is_taken_from_the_build_define(self):
        self._dump(self.source, CONFIG)
        result = self._run(defines=["ENV=prod", "GOOGLE_MAPS_API_KEY=placeholder=key"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self._load(self.app_plist)["GMSApiKey"], "placeholder=key")
        self.assertNotIn("placeholder=key", result.stdout + result.stderr)

        # A later build without the key must not keep the old one.
        result = self._run(defines=["ENV=prod", "GOOGLE_MAPS_API_KEY="])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("GMSApiKey", self._load(self.app_plist))

    def test_missing_file_stops_release(self):
        result = self._run("Release")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("GoogleService-Info.plist is missing", result.stderr)

    def test_missing_file_only_warns_in_debug_and_clears_stale_copy(self):
        self._dump(self.bundled, CONFIG)
        result = self._run("Debug")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("warning:", result.stdout)
        self.assertFalse(self.bundled.exists())

    def test_wrong_app_or_project_stops_every_build(self):
        for key in ("BUNDLE_ID", "PROJECT_ID"):
            self._dump(self.source, dict(CONFIG, **{key: "someone-else"}))
            self.assertNotEqual(self._run("Debug").returncode, 0, key)
            self.assertFalse(self.bundled.exists())

    def test_no_oauth_client_stops_release(self):
        data = dict(CONFIG)
        del data["CLIENT_ID"]
        self._dump(self.source, data)
        self.assertNotEqual(self._run("Release").returncode, 0)
        self.assertEqual(self._run("Debug").returncode, 0)

    def test_configures_the_built_app_and_is_repeatable(self):
        self._dump(self.source, CONFIG)
        for _ in range(2):
            result = self._run()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("placeholder", result.stdout + result.stderr)
        built = self._load(self.app_plist)
        self.assertEqual(built["GIDClientID"], CONFIG["CLIENT_ID"])
        self.assertEqual(
            [entry["CFBundleURLSchemes"] for entry in built["CFBundleURLTypes"]],
            [["azaman"], [CONFIG["REVERSED_CLIENT_ID"]]],
        )
        self.assertEqual(self._load(self.bundled), CONFIG)


class NativeProjectTest(unittest.TestCase):
    def test_apple_sign_in_entitlement(self):
        with open(ROOT / "ios" / "Runner" / "Runner.entitlements", "rb") as handle:
            entitlements = plistlib.load(handle)
        self.assertEqual(
            entitlements["com.apple.developer.applesignin"], ["Default"]
        )
        self.assertIn(
            "applinks:azaman.me",
            entitlements["com.apple.developer.associated-domains"],
        )

    def test_push_is_enabled(self):
        with open(ROOT / "ios" / "Runner" / "Runner.entitlements", "rb") as handle:
            self.assertIn("aps-environment", plistlib.load(handle))
        with open(ROOT / "ios" / "Runner" / "Info.plist", "rb") as handle:
            self.assertEqual(
                plistlib.load(handle)["UIBackgroundModes"], ["remote-notification"]
            )

    def test_privacy_manifest_is_bundled_and_declares_no_tracking(self):
        with open(ROOT / "ios" / "Runner" / "PrivacyInfo.xcprivacy", "rb") as handle:
            manifest = plistlib.load(handle)
        self.assertIs(manifest["NSPrivacyTracking"], False)
        self.assertEqual(manifest["NSPrivacyTrackingDomains"], [])
        for entry in manifest["NSPrivacyCollectedDataTypes"]:
            self.assertIs(entry["NSPrivacyCollectedDataTypeTracking"], False)
            self.assertTrue(entry["NSPrivacyCollectedDataTypePurposes"])
        project = (ROOT / "ios" / "Runner.xcodeproj" / "project.pbxproj").read_text(
            encoding="utf-8"
        )
        self.assertIn("PrivacyInfo.xcprivacy in Resources */,", project)

    def test_build_phase_is_wired_after_resources(self):
        project = (ROOT / "ios" / "Runner.xcodeproj" / "project.pbxproj").read_text(
            encoding="utf-8"
        )
        phases = project.split("97C146ED1CF9000F007C117D /* Runner */ = {")[1]
        phases = phases.split("buildRules")[0]
        self.assertLess(
            phases.index("/* Resources */"), phases.index("/* Firebase Config */")
        )
        self.assertIn("scripts/firebase_config.sh", project)

    def test_owner_files_are_ignored(self):
        root = (ROOT / ".gitignore").read_text(encoding="utf-8")
        ios = (ROOT / "ios" / ".gitignore").read_text(encoding="utf-8")
        self.assertIn("GoogleService-Info.plist", root)
        self.assertIn("Flutter/Owner.xcconfig", ios)
        for name in ("Debug", "Release"):
            text = (ROOT / "ios" / "Flutter" / f"{name}.xcconfig").read_text(
                encoding="utf-8"
            )
            self.assertIn('#include? "Owner.xcconfig"', text)


if __name__ == "__main__":
    unittest.main()
