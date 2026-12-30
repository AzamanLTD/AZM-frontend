"""Verify the actual Flutter sound clips in an Android delivery archive."""

from pathlib import Path
import sys
import zipfile


def check(archive: Path, root: Path) -> None:
    prefix = "base/" if archive.suffix == ".aab" else ""
    with zipfile.ZipFile(archive) as package:
        for clip in ("sent", "reaction", "incoming"):
            relative = f"assets/audio/{clip}.wav"
            asset = prefix + "assets/flutter_assets/" + relative
            original = (root / relative).read_bytes()
            if not original.startswith(b"RIFF") or len(original) <= 44:
                raise ValueError(f"Invalid source clip: {relative}")
            if package.namelist().count(asset) != 1 or package.read(asset) != original:
                raise ValueError(f"{archive.name} has missing, duplicate or stale {relative}")
    print(f"{archive.name} matches all three chat sounds.")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Pass at least one APK or Android App Bundle.")
    for path in sys.argv[1:]:
        check(Path(path), Path(__file__).resolve().parents[2])
