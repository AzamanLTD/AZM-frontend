"""Run the simulator upload checks without Xcode or an actual app."""
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from tool.ci.check_ios_simulator import simulator, validate


class SimulatorChecks(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.app = Path(directory.name) / "Runner.app"
        self.kernel = self.app / "Frameworks/App.framework/flutter_assets/kernel_blob.bin"
        self.kernel.parent.mkdir(parents=True)
        self.kernel.write_bytes(b"kernel")
        self.write_info()

    def write_info(self, **changes):
        info = {"CFBundleIdentifier": "com.azaman.app", "CFBundleExecutable": "Runner",
                "CFBundleSupportedPlatforms": ["iPhoneSimulator"], **changes}
        (self.app / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

    def test_rejects_device_build_and_wrong_bundle(self):
        for changes in [{"CFBundleSupportedPlatforms": ["iPhoneOS"]},
                        {"CFBundleIdentifier": "another.app"}, {"GMSApiKey": "private"},
                        {"GIDClientID": "private"}]:
            self.write_info(**changes)
            with self.assertRaises(ValueError):
                validate(self.app)

    def test_rejects_bundled_configuration_even_in_an_embedded_framework(self):
        for name in ["GoogleService-Info.plist", "embedded.mobileprovision", "signing.p12"]:
            item = self.kernel.parent / name
            item.touch()
            with self.assertRaises(ValueError):
                validate(self.app)
            item.unlink()

    def test_requires_flutter_debug_assets(self):
        self.kernel.unlink()
        with self.assertRaises(ValueError):
            validate(self.app)

    @patch("tool.ci.check_ios_simulator.subprocess.run")
    def test_verifies_architecture_of_every_embedded_dependency(self, run):
        (self.app / "Frameworks/WebRTC.framework").mkdir()
        validate(self.app)
        self.assertEqual({Path(call.args[0][2]).name for call in run.call_args_list},
                         {"Runner", "App", "Flutter", "WebRTC"})
        for call in run.call_args_list:
            self.assertEqual(call.args[0][-2:], ["-verify_arch", "arm64"])
            self.assertTrue(call.kwargs["check"])

    def test_selects_newest_available_idle_iphone(self):
        phone = {"isAvailable": True, "state": "Shutdown", "name": "iPhone 16", "udid": "new"}
        self.assertEqual(simulator({
            "com.apple.CoreSimulator.SimRuntime.iOS-18-9": [dict(phone, udid="old")],
            "com.apple.CoreSimulator.SimRuntime.iOS-18-10": [phone],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-0": [
                dict(phone, isAvailable=False), dict(phone, name="iPad Pro"),
                dict(phone, state="Booted"),
            ],
        }), "new")
        with self.assertRaises(ValueError):
            simulator({})
