import argparse
import hashlib
import json
from pathlib import Path


def export(manifest, output):
    """Reproduce each immutable download from the reviewed sticker catalogue."""
    output.mkdir(parents=True, exist_ok=True)
    root = Path(__file__).resolve().parents[1] / "assets/stickers/packs"
    for pack in json.loads(manifest.read_text(encoding="utf8"))["packs"]:
        key = pack["id"]
        if not key.isascii() or not key.replace("-", "").isalnum():
            raise ValueError("Invalid release ID")
        data = bytearray()
        for entry in pack["stickers"]:
            path = root / Path(entry["legacyPath"]).name
            raw = path.read_bytes()
            if (path.suffix != ".tgs" or len(raw) != entry["bytes"]
                    or hashlib.sha256(raw).hexdigest() != entry["sha256"]):
                raise ValueError(f"Artwork mismatch for {path.name}")
            data.extend(raw)
        if not data or len(data) != pack["bytes"]:
            raise ValueError(f"Invalid size for {key}")
        digest = hashlib.sha256(data).hexdigest()
        target = output / f"{key}-{digest[:16]}.tgs"
        target.write_bytes(data)
        print(target.name, len(data), digest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    export(args.manifest, args.output)
