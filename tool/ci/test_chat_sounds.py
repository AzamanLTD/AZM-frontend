"""Exercise the release gate using the real short audio assets and throwaway archives."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import warnings
import zipfile

from tool.ci.check_chat_sounds import check, check_ios, validate_clip

ROOT = Path(__file__).resolve().parents[2]
CUES = {key: (ROOT / f"assets/audio/{key}.wav").read_bytes()
        for key in ("sent", "reaction", "incoming")}


class DeliveryTest(unittest.TestCase):
    def archive(self, bundle=False, native=True, name=True, duplicate=False, stale=False):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        file = Path(temp.name) / ("test.aab" if bundle else "test.apk")
        prefix = "base/" if bundle else ""
        with zipfile.ZipFile(file, "w") as package:
            for key, data in CUES.items():
                path = prefix + f"assets/flutter_assets/assets/audio/{key}.wav"
                package.writestr(path, data[:-2] if stale and key == "sent" else data)
                if duplicate and key == "reaction":
                    with warnings.catch_warnings():
                        warnings.simplefilter("ignore", UserWarning)
                        package.writestr(path, data)
            package.writestr(
                "base/resources.pb" if bundle else "resources.arsc",
                "azaman_incoming".encode("utf-8" if bundle else "utf-16le") if name else b"other",
            )
            if native:
                package.writestr(prefix + "res/x.wav", CUES["incoming"])
        return file

    def test_ios_requires_the_received_sound_in_the_bundle_root(self):
        with TemporaryDirectory() as tmp:
            app = Path(tmp) / "Runner.app"
            flutter = app / "Frameworks/App.framework/flutter_assets/assets/audio"
            flutter.mkdir(parents=True)
            (flutter / "incoming.wav").write_bytes(CUES["incoming"])
            native = app / "azaman_incoming.wav"
            with self.assertRaisesRegex(ValueError, "iOS notification"):
                check_ios(app, ROOT)
            native.write_bytes(CUES["sent"])
            with self.assertRaisesRegex(ValueError, "iOS notification"):
                check_ios(app, ROOT)
            native.write_bytes(CUES["incoming"])
            check_ios(app, ROOT)

    def test_both_android_formats_accept_renamed_native_file(self):
        for bundle in (False, True):
            with self.subTest(bundle=bundle):
                check(self.archive(bundle=bundle), ROOT)

    def test_flutter_copy_alone_is_insufficient(self):
        for options in ({"native": False}, {"name": False}, {"bundle": True, "native": False}):
            with self.subTest(options=options), self.assertRaisesRegex(ValueError, "Android"):
                check(self.archive(**options), ROOT)

    def test_rejects_duplicate_or_stale_flutter_clips(self):
        for options in ({"duplicate": True}, {"stale": True}):
            with self.subTest(options=options), self.assertRaisesRegex(ValueError, "stale"):
                check(self.archive(**options), ROOT)

    def test_rejects_invalid_truncated_and_flat_sources(self):
        clip = CUES["sent"]
        start = clip.index(b"data") + 8
        for bad in (b"RIFF", clip[:-14], clip[:start] + bytes(len(clip) - start)):
            with self.assertRaises(ValueError):
                validate_clip(bad, "sent")
