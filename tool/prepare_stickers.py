"""Stage an authorised TGS pack for offline art review. Never publishes it."""
import argparse
import gzip
import io
import json
import math
import re
import tempfile
from pathlib import Path

LIMIT = 64 * 1024
EXPANDED = 1024 * 1024
KEY = re.compile(r"[a-z][a-z0-9_]{0,39}")


def unique(items):
    result = {}
    for key, value in items:
        if key in result:
            raise ValueError("Duplicate field")
        result[key] = value
    return result


def inspect_tree(value, depth=0):
    if depth > 48:
        raise ValueError("Excessive nesting")
    if isinstance(value, dict):
        if any(k in value for k in ("refId", "fonts", "chars", "ef", "masksProperties")):
            raise ValueError("Unsupported composition, text, effect or mask")
        if isinstance(value.get("x"), str):
            raise ValueError("Expressions are unsupported")
        for item in value.values():
            inspect_tree(item, depth + 1)
    elif isinstance(value, list):
        for item in value:
            inspect_tree(item, depth + 1)
    elif isinstance(value, float) and not math.isfinite(value):
        raise ValueError("Invalid animation number")


def decode(raw):
    if not raw or len(raw) > LIMIT:
        raise ValueError("Invalid TGS size")
    with gzip.GzipFile(fileobj=io.BytesIO(raw)) as stream:
        data = stream.read(EXPANDED + 1)
    if len(data) > EXPANDED:
        raise ValueError("Expanded file too large")
    doc = json.loads(data.decode("utf8"), object_pairs_hook=unique)
    if not isinstance(doc, dict) or (doc.get("w"), doc.get("h")) != (512, 512):
        raise ValueError("Expected a 512 square canvas")
    inspect_tree(doc)
    if any(type(doc.get(k)) not in (float, int) for k in ("fr", "ip", "op")):
        raise ValueError("Missing timing")
    if doc["fr"] != 60 or not 0 < doc["op"] - doc["ip"] <= 180:
        raise ValueError("Expected 60 fps and at most three seconds")
    layers = doc.get("layers")
    if doc.get("assets") or not isinstance(layers, list) or not 1 <= len(layers) <= 128:
        raise ValueError("Expected self-contained artwork")
    if not all(isinstance(layer, dict) and layer.get("ty") in (3, 4) for layer in layers):
        raise ValueError("Only shape and null layers are supported")
    if not any(layer["ty"] == 4 and isinstance(layer.get("shapes"), list)
               and layer["shapes"] and not layer.get("hd") for layer in layers):
        raise ValueError("Missing vector shapes")
    return doc


def stage(source, destination):
    if destination.exists() or not KEY.fullmatch(destination.name):
        raise ValueError("Use a new lowercase pack identifier")
    files = sorted(source.glob("*.tgs"))
    if not 1 <= len(files) <= 50:
        raise ValueError("Choose one to fifty stickers")
    entries = []
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        folder = Path(temp) / "review"
        folder.mkdir()
        for path in files:
            if path.is_symlink() or not path.is_file() or not KEY.fullmatch(path.stem):
                raise ValueError("Use regular files with lowercase identifiers")
            with path.open("rb") as stream:
                doc = decode(stream.read(LIMIT + 1))
            name = path.stem + ".json"
            (folder / name).write_text(json.dumps(doc, allow_nan=False), encoding="utf8")
            entries.append({"id": destination.name + "." + path.stem, "file": name})
        manifest = {"version": 1, "pack": destination.name, "items": entries}
        (folder / "manifest.review").write_text(json.dumps(manifest, indent=2), encoding="utf8")
        folder.rename(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    stage(args.source, args.destination)
