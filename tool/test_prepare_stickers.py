import gzip
import json
import tempfile
import unittest
from pathlib import Path

from prepare_stickers import decode, stage, EXPANDED


def sample(**changes):
    doc = dict(w=512, h=512, fr=60, ip=0, op=180, assets=[],
               layers=[dict(ty=4, shapes=[dict(ty="el", s=dict(a=0, k=[80, 80]))])])
    doc.update(changes)
    return gzip.compress(json.dumps(doc).encode())


class StickerReview(unittest.TestCase):
    def test_timing_and_canvas(self):
        for change in [dict(fr=30), dict(op=181), dict(ip=180), dict(op=True),
                       dict(w=256), dict(h=0), dict(op=float("inf"))]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                decode(sample(**change))

    def test_rejects_empty_or_unsupported_art(self):
        for change in [dict(layers=[]), dict(layers=[dict(ty=4, shapes=[])]),
                       dict(assets=[{"p": "external.png"}]), dict(layers=[dict(ty=2)]),
                       dict(layers=[dict(ty=4, shapes=[{"x": "expression"}])])]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                decode(sample(**change))

    def test_bounded_input(self):
        for raw in [b"x" * 65537, gzip.compress(b" " * (EXPANDED+1)),
                    gzip.compress(b'{"w":512,"w":512}')]:
            with self.assertRaises(ValueError):
                decode(raw)

    def test_stages_only_complete_packs(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp)
            out = source / "greetings"
            (source / "hello.tgs").write_bytes(sample())
            (source / "wave.tgs").write_bytes(sample(layers=[]))
            with self.assertRaises(ValueError):
                stage(source, out)
            self.assertFalse(out.exists())
            (source / "wave.tgs").write_bytes(sample())
            stage(source, out)
            manifest = json.loads((out / "manifest.review").read_text())
            self.assertEqual([e["id"] for e in manifest["items"]], ["greetings.hello", "greetings.wave"])
            self.assertEqual(json.loads((out / "wave.json").read_text())["fr"], 60)
            with self.assertRaises(ValueError):
                stage(source, out)
