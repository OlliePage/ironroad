"""A setup code, its link and the picture of its link. Every key here is made up."""
import contextlib
import io
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "tools" / "connection"))
import setup_code

READ_QR = """
ObjC.import('AppKit'); ObjC.import('CoreImage');
function run(argv) {
  const picture = $.CIImage.imageWithContentsOfURL($.NSURL.fileURLWithPath(argv[0]));
  const found = $.CIDetector.detectorOfTypeContextOptions('CIDetectorTypeQRCode', $(), $()).featuresInImage(picture);
  return Number(found.count) === 1 ? ObjC.unwrap(found.objectAtIndex(0).messageString) : 'none';
}
"""


def in_swift(test, name):
    """The one string of that name in a Swift test, so that both sides hold the same letters."""
    return re.search(rf'{name} = "([^"]+)"', (ROOT / "AppsTests" / "Shared" / test).read_text())[1]


class SetupCodeTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.env = self.folder / "made-up.env"
        self.env.write_text(f"READ_API_KEY=readkey{'0' * 42}\nAPP_WRITE_API_KEY=appkey{'0' * 43}\n"
                            f"NOTIFICATION_WRITE_API_KEY=notifkey{'0' * 38}\n")

    def go(self, *arguments, world="dev"):
        self.output, self.errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(self.errors):
            setup_code.main(["--env", str(self.env), *(["--world", world] if world else []), *map(str, arguments)])
        return self.output.getvalue().strip()

    def refuses(self, *arguments, **options):
        with self.assertRaises(SystemExit):
            self.go(*arguments, **options)
        self.assertEqual(self.output.getvalue(), "")
        return self.errors.getvalue()

    def test_the_code_and_its_link_are_the_ones_the_app_reads(self):
        code = in_swift("SetupCodeTests.swift", "fromScript")
        self.assertEqual(self.go(), code)
        self.assertEqual(self.go("--link"), in_swift("SetupLinkTests.swift", "fromScript"))
        self.assertEqual(self.go("--link"), setup_code.LINK + code)

    def test_the_apps_two_servers_are_the_scripts(self):
        worlds = (ROOT / "Apps" / "Shared" / "ServerWorld.swift").read_text()
        self.assertEqual(set(re.findall(r'defaultURLString: "([^"]+)"', worlds)), set(setup_code.WORLDS.values()))

    def test_a_copied_link_is_never_printed(self):
        with patch.object(setup_code.subprocess, "run") as run:
            said = self.go("--link", "--copy")
        self.assertEqual(run.call_args.kwargs["input"].decode(), in_swift("SetupLinkTests.swift", "fromScript"))
        self.assertNotIn("IRONROAD1", said)

    def test_a_link_leads_only_to_ironroads_own_servers(self):
        for wanted in (["--link"], ["--qr", self.folder / "a.png"]):
            self.assertIn("its own two servers", self.refuses("--url", "https://elsewhere.invalid", *wanted, world=None))
        self.assertTrue(self.go("--url", "https://elsewhere.invalid", world=None).startswith(setup_code.PREFIX))

    def test_a_picture_goes_in_no_checkout_and_over_no_file(self):
        self.assertIn("Git checkout", self.refuses("--qr", ROOT / "docs" / "connect.png"))
        self.assertFalse((ROOT / "docs" / "connect.png").exists())
        kept = self.folder / "kept.png"
        kept.write_text("kept")
        self.assertIn("there already", self.refuses("--qr", kept))
        self.assertEqual(kept.read_text(), "kept")

    @unittest.skipUnless(sys.platform == "darwin", "a Mac draws the picture")
    def test_the_picture_reads_back_as_the_link_and_only_its_owner_can_open_it(self):
        picture = self.folder / "connect.png"
        with patch.object(setup_code.subprocess, "run", wraps=subprocess.run) as run:
            said = self.go("--qr", picture)
        self.assertNotIn("IRONROAD1", said + " ".join(run.call_args.args[0]))
        self.assertEqual(stat.S_IMODE(picture.stat().st_mode), 0o600)
        read = subprocess.run(["osascript", "-l", "JavaScript", "-e", READ_QR, str(picture)], capture_output=True, text=True, check=True)
        self.assertEqual(read.stdout.strip(), in_swift("SetupLinkTests.swift", "fromScript"))


if __name__ == "__main__":
    unittest.main()
