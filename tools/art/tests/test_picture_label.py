"""A picture from an image model says so in its file, and nothing else in the file changes."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import picture_label as label  # noqa: E402


def chunk(name: bytes, inside: bytes) -> bytes:
    return struct.pack(">I", len(inside)) + name + inside + struct.pack(">I", zlib.crc32(name + inside))


def picture(*extra: bytes) -> bytes:
    return (label.SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)) + b"".join(extra)
            + chunk(b"IDAT", zlib.compress(b"\0\x10\x20\x30")) + chunk(b"IEND", b""))


class PictureLabelTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.one, self.two = Path(folder.name) / "one.png", Path(folder.name) / "two.png"
        self.one.write_bytes(picture())
        self.two.write_bytes(picture())

    def test_only_the_label_is_added_and_a_second_one_replaces_it(self):
        before = label.chunks(self.one.read_bytes())
        label.label(self.one, "trainedAlgorithmicMedia", "Made with this & that")
        label.label(self.one, "compositeSynthetic", "Made with this & that")
        self.assertEqual(label.read(self.one), {"kind": "compositeSynthetic", "credit": "Made with this & that"})
        after = label.chunks(self.one.read_bytes())
        self.assertEqual([c for c in after if not label.is_packet(*c)], before)
        self.assertEqual(len(after), len(before) + 1)

    def test_the_label_goes_from_a_picture_to_what_is_made_from_it(self):
        with self.assertRaises(label.LabelError):
            label.carry(self.one, self.two)
        label.label(self.one, "trainedAlgorithmicMedia", "Made with something")
        label.carry(self.one, self.two)
        self.assertEqual(label.read(self.two), label.read(self.one))

    def test_a_signed_label_or_somebody_elses_words_are_never_written_over(self):
        self.one.write_bytes(picture(chunk(b"caBX", b"signed")))
        words = label.KEY + b"\0\0\0\0" + b"<x:xmpmeta><rdf:RDF><rdf:Description><dc:rights>Theirs</dc:rights></rdf:Description></rdf:RDF></x:xmpmeta>"
        self.two.write_bytes(picture(chunk(b"iTXt", words)))
        for path in (self.one, self.two):
            before = path.read_bytes()
            with self.assertRaises(label.LabelError):
                label.label(path, "trainedAlgorithmicMedia", "Ours")
            self.assertEqual(path.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
