"""Exercise escaped HTML fragments and the actual dashboard as native programs."""

from html.parser import HTMLParser
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
APP = ROOT / "apps" / "vela-dashboard"
sys.path.insert(0, str(APP))
from dashboard_fixtures import kernel


class Page(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.tags = []
        self.text = []
        self.feed(source)
        self.close()

    def handle_starttag(self, tag, attrs):
        self.tags.append((tag, dict(attrs)))

    def handle_data(self, data):
        self.text.append(data)


class Components(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.native = self.base / "kernels.json"
        self.native.write_text(json.dumps(kernel()))

    def invoke(self, *args):
        return subprocess.run(args, cwd=self.base, capture_output=True,
                              text=True, check=True, timeout=30).stdout

    def test_components_escape_text_and_attributes(self):
        bad = """São <script>1</script> & ' onclick='x" autofocus="x"""
        source = self.base / "input.vel"
        source.write_text('''import ui
fn main() {
    input = arg(1)
    view = ui.heading(input, input)
    view = ui.join(view, ui.bar(input, "3", "7", input))
    view = ui.join(view, ui.details(input, ui.label(input)))
    print(ui.page(input, view))
}
''', encoding="utf-8")
        page = Page(self.invoke(ROOT / "vela", "run", source, "--", bad))
        self.assertEqual(page.text.count(bad), 5)
        self.assertNotIn("script", [t for t, _ in page.tags])
        bars = [attrs for t, attrs in page.tags if t == "progress"]
        self.assertEqual(bars, [{"class": "neutral", "aria-label": bad, "max": "7", "value": "3"}])

    def test_dashboard(self):
        summary = self.invoke(sys.executable, APP / "prepare.py", self.native)
        data = json.loads(summary)
        self.assertEqual((data["size"], data["win"], data["checked"]), ("3", "6", "9"))
        # Create a synthetic mixed report to exercise every verdict and escaping.
        data["0"]["vs_blood"] = "loss"
        data["0"]["vs_rust"] = "inconclusive"
        data.update(win="4", loss="1", inconclusive="1")
        data["0"]["name"] = "Açores <img src=x>"
        source = self.base / "input.json"
        source.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        dest = self.base / "report.html"
        self.invoke(ROOT / "vela", "run", APP / "main.vel", "--", source, dest)
        page = Page(dest.read_text(encoding="utf-8"))
        self.assertIn(data["0"]["name"], page.text)
        self.assertNotIn("img", [tag for tag, _ in page.tags])
        self.assertEqual(page.text.count("Win"), 4)
        self.assertEqual(page.text.count("Loss"), 1)
        self.assertEqual(page.text.count("Inconclusive"), 2)
        self.assertEqual(sum(t == "tr" and a.get("class") == "flag" for t, a in page.tags), 1)
        self.assertEqual(sum(t == "progress" for t, _ in page.tags), 9)

    def test_upstream_comparison(self):
        native = self.native
        fixture = json.loads(native.read_bytes())
        fixture.update(upstream_commit="test", checksums={})
        fixture["cases"] = {name: case for name, case in zip(
            ("vec_sum_i64", "u64_to_str", "vec_index_write"), fixture["cases"].values())}
        for case in fixture["cases"].values():
            case["cpu_ns"].update(c={"median": 7000}, php={"median": 13000})
        source = self.base / "bvr.json"
        source.write_text(json.dumps(fixture))
        cmd = [sys.executable, APP / "prepare.py", native, "--upstream", source]
        summary = self.base / "summary.json"
        summary.write_text(self.invoke(*cmd))
        dest = self.base / "report.html"
        self.invoke(ROOT / "vela", "run", APP / "main.vel", "--", summary, dest)
        page = Page(dest.read_text())
        self.assertIn("Indexed writes", page.text)
        self.assertIn("6 / 6", page.text)
        self.assertEqual(page.text.count("0.007"), 3)
        repeat = self.base / "bvr-repeat.json"
        fixture["time_utc"] = "2026-01-01T12:00:00+00:00"
        repeat.write_text(json.dumps(fixture))
        summary.write_text(self.invoke(*cmd, "--upstream-repeat", repeat))
        self.invoke(ROOT / "vela", "run", APP / "main.vel", "--", summary, dest)
        self.assertIn("Blood BVR · repeat run", Page(dest.read_text()).text)
        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke(*cmd, "--upstream-repeat", source)
        fixture["environment"]["cpu"] = "different processor"
        source.write_text(json.dumps(fixture))
        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke(*cmd)

    def test_supplement_requires_the_matching_report(self):
        native = self.native
        # Test-only times exercise rendering and fingerprint validation.
        extra = {
            "rounds": 6,
            "environment": {"clang": "fixture", "php": "fixture", "input_sha256": "wrong"},
            "cases": {name: {"cpu_ns": {k: {"median": v} for k, v in
                                          (("vela", 333000), ("c", 111000), ("php", 222000))}}
                      for name in json.loads(native.read_bytes())["cases"]},
        }
        source = self.base / "extra.json"
        command = [sys.executable, APP / "prepare.py", native, "--replay", source]
        source.write_text(json.dumps(extra))
        with self.assertRaises(subprocess.CalledProcessError) as rejected:
            self.invoke(*command)
        self.assertIn("another native report", rejected.exception.stderr)
        extra["environment"]["input_sha256"] = hashlib.sha256(native.read_bytes()).hexdigest()
        source.write_text(json.dumps(extra))
        summary = self.base / "summary.json"
        summary.write_text(self.invoke(*command), encoding="utf-8")
        dest = self.base / "report.html"
        self.invoke(ROOT / "vela", "run", APP / "main.vel", "--", summary, dest)
        page = Page(dest.read_text(encoding="utf-8"))
        self.assertIn("C and PHP replay", page.text)
        self.assertIn("6 / 6", page.text)
        self.assertEqual(page.text.count("0.111"), 3)
        self.assertEqual(page.text.count("0.222"), 3)
        self.assertEqual(page.text.count("0.333"), 3)


if __name__ == "__main__":
    unittest.main()
