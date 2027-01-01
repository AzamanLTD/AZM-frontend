"""Verify Android delivery audio and the Apple notification cue in an iOS app."""

from io import BytesIO
from pathlib import Path
import struct
import sys
import wave
import zipfile


def validate_clip(data: bytes, name: str) -> None:
    """Release cues are short mono PCM clips. A matching broken source must fail."""
    try:
        with wave.open(BytesIO(data), "rb") as clip:
            if clip.getsampwidth() != 2 or clip.getnchannels() != 1:
                raise ValueError(f"Expected 16-bit mono audio: {name}")
            frames = clip.getnframes()
            if frames == 0 or clip.getframerate() <= 0:
                raise ValueError(f"Empty audio: {name}")
            samples = clip.readframes(frames)
    except (wave.Error, EOFError, struct.error) as error:
        raise ValueError(f"Invalid source clip: {name}") from error
    if len(samples) != frames * 2:
        raise ValueError(f"Truncated audio: {name}")
    # A constant sample (including a DC offset) has no sound. Do not
    # normalize, change volume or attempt to predict the device settings.
    values = [sample for sample, in struct.iter_unpack("<h", samples)]
    if min(values) == max(values):
        raise ValueError(f"Silent audio: {name}")


def native_copy(package: zipfile.ZipFile, prefix: str, expected: bytes) -> None:
    # Android can shorten res/raw/azaman_incoming.wav to res/aG.wav.
    # Match actual bytes independently of the Flutter asset and require
    # the resource name used by RawResourceAndroidNotificationSound.
    table = "base/resources.pb" if prefix else "resources.arsc"
    if package.namelist().count(table) != 1:
        raise ValueError("Missing or ambiguous Android resource table")
    names = package.read(table)
    if not any("azaman_incoming".encode(codec) in names for codec in ("utf-8", "utf-16le")):
        raise ValueError("Missing Android notification resource name")
    if not any(
        entry.filename.startswith(prefix + "res/")
        and entry.file_size == len(expected)
        and package.read(entry) == expected
        for entry in package.infolist()
    ):
        raise ValueError("Missing or stale native Android notification sound")


def check_ios(app: Path, root: Path) -> None:
    """APNs resolves a named sound in the app bundle, outside Flutter assets."""
    expected = (root / "assets/audio/incoming.wav").read_bytes()
    validate_clip(expected, "incoming.wav")
    native = app / "azaman_incoming.wav"
    if not native.is_file() or native.read_bytes() != expected:
        raise ValueError("Missing or stale native iOS notification sound")
    print(f"{app.name} contains the Azaman notification sound.")


def check(archive: Path, root: Path) -> None:
    prefix = "base/" if archive.suffix == ".aab" else ""
    with zipfile.ZipFile(archive) as package:
        for clip in ("sent", "reaction", "incoming"):
            relative = f"assets/audio/{clip}.wav"
            asset = prefix + "assets/flutter_assets/" + relative
            original = (root / relative).read_bytes()
            validate_clip(original, relative)
            if clip == "incoming":
                native_copy(package, prefix, original)
            if package.namelist().count(asset) != 1 or package.read(asset) != original:
                raise ValueError(f"{archive.name} has missing, duplicate or stale {relative}")
    print(f"{archive.name} matches all three chat sounds and the Android notification copy.")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Pass at least one APK, Android App Bundle or iOS app.")
    for path in sys.argv[1:]:
        target = Path(path)
        verify = check_ios if target.suffix == ".app" else check
        verify(target, Path(__file__).resolve().parents[2])
