"""Run from the Vela workspace. Native tests keep AppKit windows offscreen."""
import json
from pathlib import Path
import platform
import subprocess
import tempfile
import unittest

PACKAGE = Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
DESKTOP = PACKAGE / "desktop"
UI = PACKAGE / "ui"


def run(*command, check=True):
    return subprocess.run(command, cwd=ROOT, capture_output=True, check=check, timeout=90, text=True)


class Portable(unittest.TestCase):
    def test_vela(self):
        output = run(ROOT / "vela", "run", DESKTOP / "desktop_test.vel")
        self.assertIn("layout, input and motion passed", output.stdout)


@unittest.skipUnless((platform.system(), platform.machine()) == ("Darwin", "arm64"), "AppKit on Apple Silicon")
class Native(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.folder = Path(tmp.name)
        for app in ("counter", "checklist", "gallery", "list"):
            run(UI, "build", DESKTOP / (app + ".vel"), "-o", cls.folder / app)

    def replay(self, app, steps, error=None):
        data = self.folder / "steps.json"
        data.write_text(json.dumps(steps), encoding="utf-8")
        with tempfile.TemporaryDirectory() as output:
            png = Path(output) / "view.png"
            tree = Path(output) / "tree.json"
            result = run(self.folder / app, "--snapshot", png, "--replay", data, "--inspect", tree, check=False)
            if error:
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(error, result.stderr)
                self.assertFalse(png.exists())
                return
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"))
            return json.loads(tree.read_text(encoding="utf-8"))

    def test_counter_and_resize(self):
        tree = self.replay("counter", [{"key": "add"}, {"key": "add"}, {"width": 500, "height": 240}])
        self.assertEqual(tree["count"]["value"], "Count 2")
        self.assertEqual(tree["root"]["frame"], [0, 0, 500, 240])
        self.assertEqual(tree["reset"]["frame"][0] + tree["reset"]["frame"][2], 478)
        tree = self.replay("counter", [{"key": "add"}, {"key": "reset"}])
        self.assertFalse(tree["reset"]["enabled"])
        self.assertEqual(tree["count"]["value"], "Count 0")
        self.replay("counter", [{"key": "reset"}], "disabled control")
        self.replay("counter", [{"key": "missing"}], "missing control")

    def test_keyboard(self):
        tree = self.replay("counter", [{"shortcut": "return"}, {"shortcut": "r"}, {"shortcut": "return"}])
        self.assertEqual(tree["count"]["value"], "Count 1")

    def test_checklist(self):
        draft = "Café 🌊 <north>"
        tree = self.replay("checklist", [
            {"key": "item2"}, {"key": "draft", "value": draft}, {"key": "add"},
            {"key": "theme"}, {"key": "filter", "value": "1"}])
        self.assertEqual(tree["count"]["value"], "3 of 7 packed")
        self.assertEqual(tree["progress"]["value"], 42)
        self.assertEqual(tree["theme"]["state"], 1)
        self.assertEqual(tree["item6"]["label"], draft)
        self.assertNotIn("item2", tree)
        self.assertFalse(tree["add"]["enabled"])
        tree = self.replay("checklist", [
            {"key": "draft", "value": draft, "submit": True}, {"key": "clear"}])
        self.assertEqual(tree["count"]["value"], "0 of 5 packed")
        self.assertEqual(tree["item6"]["label"], draft)
        self.assertNotIn("item0", tree)

    def test_gallery(self):
        tree = self.replay("gallery", [
            {"key": "speed", "value": "60"}, {"key": "mode", "value": "2"},
            {"key": "right"}, {"key": "notes", "value": "One\nTwo"}])
        self.assertIn("680 ms", tree["delay"]["value"])
        self.assertEqual(tree["mode"]["value"], 2)
        self.assertEqual(tree["notes"]["value"], "One\nTwo")
        self.assertEqual(tree["preview"]["label"], "Spring at 750")
        self.replay("gallery", [{"key": "mode", "value": "3"}], "invalid choice")

    def test_virtual_list(self):
        jump = {"key": "list", "value": "32000"}
        tree = self.replay("list", [jump, {"key": "row1000"}, {"key": "list", "value": "0"}, jump])
        self.assertEqual(tree["row1000"]["state"], 1)
        self.assertEqual(tree["row1000"]["frame"][1], tree["list"]["frame"][1])
        self.assertNotIn("row0", tree)
        self.assertLessEqual(sum(name.startswith("row") for name in tree), 14)

    def test_app(self):
        output = self.folder / "Test Counter.app"
        cmd = (UI, "app", DESKTOP / "counter.vel", "-o", output, "--id", "org.example.counter")
        run(*cmd)
        self.assertNotEqual(run(*cmd, check=False).returncode, 0)
        run("codesign", "--verify", "--strict", output)
        self.replay(output / "Contents" / "MacOS" / "VelaApp", [{"key": "add"}])


if __name__ == "__main__":
    unittest.main()
