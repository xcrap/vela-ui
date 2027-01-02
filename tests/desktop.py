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
    return subprocess.run(command, cwd=ROOT, capture_output=True, check=check, timeout=180, text=True)


class Portable(unittest.TestCase):
    def test_signing_identity(self):
        import runpy
        from unittest.mock import patch
        identity = runpy.run_path(str(PACKAGE / "native/release.py"))["identity"]
        name = "Developer ID Application: Sofia Sá (1234567890)"
        entry = '  1) ' + 'A' * 40 + ' "' + name + '"\n'
        with patch.object(subprocess, "check_output", return_value=entry):
            self.assertEqual(identity(name.replace("á", "a\u0301")), "A" * 40)
            with self.assertRaises(ValueError):
                identity(name[:30])
        with patch.object(subprocess, "check_output", return_value=entry + entry.replace("A"*40, "B"*40)):
            with self.assertRaises(ValueError):
                identity(name)

    def test_new(self):
        with tempfile.TemporaryDirectory() as output:
            app = Path(output)/"Example"
            run(UI, "new", app)
            self.assertTrue((app/"main.vel").is_file())
            duplicate = run(UI, "new", app, check=False)
            self.assertNotEqual(duplicate.returncode, 0)
            result = run(UI, "replay", app/"main.vel")
            self.assertEqual(json.loads(result.stdout)["title"], "Counter")

    def test_distinct_messages(self):
        with tempfile.TemporaryDirectory() as output:
            app = Path(output)/"Example"
            run(UI, "new", app)
            probe = app/"probe.vel"
            for value in ('typed.View("button", desktop.Action.Click, {})', 'typed.Command("timer", 50, {})'):
                for case, valid in (("messages.App.Add", True), ("messages.Child.Increment", False)):
                    expr = value.format(case)
                    probe.write_text("import typed\nimport desktop\nimport messages\nfn main() {\n    item = " + expr + "\n}\n")
                    result = run(ROOT / "vela", "check", probe, "--json", check=False)
                    report = json.loads(result.stdout)
                    self.assertEqual(report["ok"], valid, result.stdout)
                    if not valid:
                        self.assertEqual(report["code"], "type_mismatch")
                        self.assertIn("Child", report["message"])
                        self.assertIn("App", report["message"])

    def test_components(self):
        output = run(ROOT / "vela", "run", DESKTOP / "features.vel")
        self.assertIn("component checks passed", output.stdout)

    def test_parity(self):
        output = run(ROOT / "vela", "run", DESKTOP / "parity.vel")
        self.assertIn("parity checks passed", output.stdout)

    def test_portable_stream(self):
        actions = [
            dict(action=4, width=390, height=800),
            dict(action=0, key="new"),
            dict(action=1, key="title", value="Lagoa 🌊: north"),
            dict(action=0, key="confirm"),
        ]
        with tempfile.TemporaryDirectory() as output:
            path = Path(output) / "actions.json"
            path.write_text(json.dumps(actions))
            result = run(UI, "replay", DESKTOP / "admin.vel", "--steps", path)
            state = json.loads(result.stdout)
            self.assertEqual(state["width"], 390)
            nodes = {item["key"]: item for item in state["nodes"]}
            self.assertIn("navigation", nodes)
            self.assertNotIn("rail", nodes)
            # On phones the entire summary opens the editor. Its accessible
            # name and the visible title must both preserve the input.
            self.assertEqual(nodes["edit.19"]["style"]["label"], "Lagoa 🌊: north")
            self.assertEqual(nodes["edit.19"]["style"]["click"], "1")
            self.assertEqual(nodes["story.19.title"]["title"], "Lagoa 🌊: north")
            self.assertEqual(nodes["story.19.details"]["parent"], "edit.19")

    def test_engine(self):
        for module in ('engine_test', 'transfer_test'):
            run(ROOT/'vela', 'run', DESKTOP/(module+'.vel'))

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
        for app in ("dropzone", "sprites", "counter", "checklist", "gallery", "list", "admin", "widgets", "gpu", "multi", "sections", "catalog", "console", "vt"):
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

    def test_file_drop(self):
        tree = self.replay("dropzone", [{"key":"inbox", "files":["/tmp/Pico\n2026.jpg","/tmp/海:2.png"]}])
        self.assertEqual(tree["count"]["label"], "Files received · 2")
        self.assertEqual(tree["last"]["label"], "/tmp/海:2.png")
        for paths in ([], ["relative"], ["/tmp/test", 4], ["/tmp/invalid\x00"]):
            self.replay("dropzone", [{"key":"inbox", "files":paths}], "invalid file drop")
        self.replay("dropzone", [{"key":"root", "files":["/tmp/a"]}], "invalid file drop")

    def test_fitted_images(self):
        tree = self.replay("sprites", [])
        for key, label in (("wide", "Green banner"), ("tall", "Orange flag")):
            self.assertEqual(tree[key]["role"], "AXImage")
            self.assertEqual(tree[key]["label"], label)
            self.assertEqual(tree[key]["frame"][2:], [160, 160])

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

    def test_sections(self):
        tree = self.replay("sections", [{"key": "list", "value": "800"}, {"key": "track.20.expand"}])
        self.assertEqual(tree["heading"]["value"], "Session 2")
        self.assertEqual(tree["track.20"]["frame"][1:], [52, 410, 72])
        self.assertIn("track.20.info", tree)
        self.assertNotIn("track.0", tree)

    def test_virtual_list(self):
        jump = {"key": "list", "value": "32000"}
        tree = self.replay("list", [jump, {"key": "row1000"}, {"key": "list", "value": "0"}, jump])
        self.assertEqual(tree["row1000"]["state"], 1)
        self.assertEqual(tree["row1000"]["frame"][1], tree["list"]["frame"][1])
        self.assertNotIn("row0", tree)
        self.assertLessEqual(sum(name.startswith("row") for name in tree), 14)

    def test_live_resize(self):
        tree = self.replay("admin", [
            {"key": "check.0"},
            {"live": True, "width": 390, "height": 844, "expect": "navigation"},
            {"live": True, "width": 1240, "height": 720, "expect": "rail"},
        ])
        self.assertNotIn("navigation", tree)
        self.assertEqual(tree["selection"]["value"], "1 selected")

    def test_page_controls(self):
        tree = self.replay("admin", [{"key":"page.next"}, {"key":"page.size","value":"1"},
                {"key":"filter","value":"2"}, {"key":"search","value":"tea"}, {"key":"filters.clear"}])
        self.assertEqual(tree["page.total"]["value"], "1–12 of 18")
        self.assertEqual(tree["page.size"]["value"],1)
        self.assertNotIn("filters.clear",tree)
        tree = self.replay("admin", [{"key":"review"},{"key":"search","value":"tea"},{"shortcut":"escape"}])
        self.assertEqual(tree["page.total"]["value"], "1–8 of 18")
        self.assertEqual(tree["table"]["frame"][3],464)

    def test_admin_selection(self):
        steps = [{"key": "check.0"}, {"key": "selectAll"}, {"key": "check.2"},
                 {"key": "page.next"}, {"key": "bulk"}, {"key": "confirm"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["notice.message"]["value"], "Archived 17 stories")
        self.assertIn("edit.2", tree)
        self.assertEqual(tree["page.total"]["value"], "1–1 of 1")
        tree = self.replay("admin", steps + [{"key": "notice.undo"}])
        self.assertEqual(tree["page.total"]["value"], "1–8 of 18")
        self.assertNotIn("notice.undo", tree)
        tree = self.replay("admin", [{"key": "page.all"}, {"key": "page.next"}, {"key": "check.9"},
            {"key": "sort.0"}])
        self.assertEqual(tree["selection"]["value"], "9 selected")

    def test_admin_editor_and_modal(self):
        tree = self.replay("admin", [{"shortcut": "n"}])
        self.assertTrue(tree["title"]["focused"])
        self.assertNotIn("title.error", tree)
        self.assertTrue(tree["stories"]["blocked"])
        self.assertFalse(tree["confirm"]["enabled"])
        self.replay("admin", [{"key": "new"}, {"key": "columns"}], "blocked by modal")
        title = "Açores 🌿"
        steps = [{"key": "new"}, {"key": "title", "value": title}, {"key": "author", "value": "2"},
                 {"key": "topic", "value": "3"}, {"key": "status", "value": "1"}, {"key": "confirm"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["edit.19"]["label"], title)
        self.assertEqual(tree["story.19.status"]["value"], "In review")
        self.assertEqual(tree["story.19.writer"]["value"], "Rita Lopes")
        closing = steps + [{"key":"open.19"}, {"key":"title","value":"No"}, {"shortcut":"escape"}]
        tree = self.replay("admin", closing)
        self.assertTrue(tree["keep"]["focused"])
        self.assertEqual(tree["discard"]["label"], "Discard changes")
        tree = self.replay("admin", closing + [{"key":"discard"}])
        self.assertEqual(tree["edit.19"]["label"],title)
        self.assertNotIn("dialog",tree)

    def test_story_changes(self):
        for field, value in (("body", "A new paragraph"), ("author", "2"), ("topic", "1"), ("status", "1")):
            with self.subTest(field=field):
                steps = [{"key":"edit.0"}, {"key":field, "value":value}, {"key":"cancel"}]
                tree = self.replay("admin", steps)
                self.assertIn("discard", tree)
                tree = self.replay("admin", steps + [{"shortcut":"escape"}])
                self.assertEqual(str(tree[field]["value"]), value)
        for steps in ([{"key":"new"}], [{"key":"edit.0"},{"key":"mode", "value":"1"}],
                      [{"key":"edit.0"},{"key":"status","value":"1"},{"key":"status","value":"0"}]):
            self.assertNotIn("dialog", self.replay("admin", steps + [{"key":"cancel"}]))
        steps = [{"width":320,"height":620},{"key":"new"},{"key":"body","value":"No title yet"},
                 {"key":"mode","value":"1"},{"key":"cancel"},{"key":"keep"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["preview.copy"]["value"], "No title yet")
        self.assertFalse(tree["confirm"]["enabled"])
        self.assertEqual(tree["root"]["frame"][2], 320)

    def test_move_story_from_editor(self):
        self.assertNotIn("story.move", self.replay("admin", [{"key":"new"}]))
        steps = [{"key":"check.1"}, {"key":"edit.0"}, {"key":"mode","value":"1"}, {"key":"story.move"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["move.title"]["value"], "The blue hour at Sete Cidades")
        self.assertTrue(tree["cancel"]["focused"])
        tree = self.replay("admin", steps + [{"shortcut":"escape"}])
        self.assertIn("preview.copy", tree)
        tree = self.replay("admin", steps + [{"key":"cancel"}, {"key":"cancel"}])
        self.assertEqual(tree["selection"]["value"], "1 selected")
        moved = steps + [{"key":"confirm"}]
        tree = self.replay("admin", moved)
        self.assertNotIn("edit.0", tree)
        self.assertIn("edit.1", tree)
        self.assertEqual(tree["notice.message"]["value"], "Archived 1 story")
        self.assertIn("edit.0", self.replay("admin", moved + [{"key":"notice.undo"}]))
        restored = moved + [{"key":"archive"}, {"key":"edit.0"}, {"key":"story.move"}, {"key":"confirm"}]
        tree = self.replay("admin", restored)
        self.assertEqual(tree["notice.message"]["value"], "Restored 1 story")
        self.assertNotIn("edit.0", tree)
        self.assertIn("edit.0", self.replay("admin", restored + [{"key":"notice.undo"}]))

    def test_move_edited_review(self):
        steps = [{"width":320,"height":548}, {"key":"navigation","value":"1"}, {"key":"review.1"},
                 {"key":"body","value":"São Miguel 🌊"}, {"key":"story.move"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["confirm"]["label"], "Save and archive")
        self.assertEqual(self.replay("admin", steps + [{"key":"cancel"}])["body"]["value"], "São Miguel 🌊")
        tree = self.replay("admin", steps + [{"key":"confirm"}, {"key":"notice.undo"}, {"key":"review.1"}])
        self.assertEqual(tree["body"]["value"], "São Miguel 🌊")
        tree = self.replay("admin", [{"key":"edit.0"}, {"key":"title","value":" "}])
        self.assertFalse(tree["story.move"]["enabled"])
        title = "Café dos Açores — ひらがな 🌊 " * 18
        tree = self.replay("admin", [{"width":320,"height":548}, {"key":"edit.0"},
                                     {"key":"title","value":title}, {"key":"story.move"}])
        self.assertEqual(tree["move.title"]["value"], title)
        self.assertGreater(tree["move.title"]["frame"][3], tree["move.head"]["frame"][3])
        self.assertLess(sum(tree["confirm"]["frame"][1::2]), 548)

    def test_native_close_with_edits(self):
        for request in ("window", "application"):
            steps = [{"key":"edit.0"}, {"key":"body","value":"Still writing"},
                     {"key":"mode","value":"1"}, {"requestClose":request}]
            tree = self.replay("admin", steps)
            self.assertTrue(tree["keep"]["focused"])
            self.assertEqual(tree["discard"]["label"], "Discard and quit")
            tree = self.replay("admin", steps + [{"key":"keep"}])
            self.assertEqual(tree["preview.copy"]["value"], "Still writing")
            tree = self.replay("admin", steps + [{"shortcut":"escape"}, {"key":"cancel"}])
            self.assertEqual(tree["discard"]["label"], "Discard changes")
        self.replay("admin", [{"key":"new"}, {"key":"body","value":"Edit"}, {"key":"body","value":""},
                              {"requestClose":"window"}], "window close was not intercepted")
        self.replay("admin", [{"key":"edit.0"}, {"key":"body","value":"Saved"}, {"key":"confirm"},
                              {"requestClose":"application"}], "application quit was not intercepted")

    def test_writing(self):
        body = "One two\n\nThree 🌊"
        steps = [{"key":"edit.0"}, {"key":"body","value":body}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["word.count"]["value"], "4 words")
        steps += [{"key":"mode", "value":"1"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["preview.copy"]["value"], body)
        tree = self.replay("admin", steps + [{"key":"confirm"}, {"key":"edit.0"}])
        self.assertEqual(tree["body"]["value"], body)
        tree = self.replay("admin", [{"key":"search", "value":"missing-title"}, {"key":"empty.action"}])
        self.assertIn("edit.0", tree)

    def test_preview_missing_title(self):
        steps = [{"width":320,"height":600}, {"key":"new"}, {"key":"body","value":"São Miguel"},
                 {"key":"status","value":"1"}, {"key":"mode","value":"1"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["preview.status"]["value"], "In review")
        self.assertEqual(tree["dirty"]["value"], "Unsaved")
        self.assertFalse(tree["confirm"]["enabled"])
        self.assertEqual(tree["preview.addTitle"]["label"], "Add a title to save")
        steps.append({"key":"preview.addTitle"})
        tree = self.replay("admin", steps)
        self.assertTrue(tree["title"]["focused"])
        self.assertEqual(tree["body"]["value"], "São Miguel")
        steps += [{"key":"title","value":"Açores"}, {"key":"mode","value":"1"}]
        tree = self.replay("admin", steps)
        self.assertTrue(tree["confirm"]["enabled"])
        self.assertNotIn("preview.addTitle", tree)

    def test_reading_estimate(self):
        for count, estimate in [(0, None), (1, "1 min read"), (200, "1 min read"), (201, "2 min read")]:
            with self.subTest(count=count):
                body = "  \n".join(["Açores"] * count)
                steps = [{"width":320,"height":600}, {"key":"new"}, {"key":"body","value":body}]
                for mode in ("0", "1"):
                    tree = self.replay("admin", steps + [{"key":"mode","value":mode}])
                    self.assertEqual(tree["word.count"]["value"], "1 word" if count == 1 else f"{count} words")
                    self.assertEqual(tree.get("read.time", {}).get("value"), estimate)
                    self.assertEqual("dirty" in tree, count > 0)
                    if count == 201 and mode == "1":
                        self.assertGreater(tree["preview.copy"]["frame"][3], tree["preview"]["frame"][3])

    def test_phone_review_and_paging(self):
        steps = [{"width":320,"height":600}]
        tree = self.replay("admin", steps)
        self.assertGreaterEqual(tree["edit.1"]["frame"][3], 44)
        self.assertGreater(tree["story.1.title"]["textHeight"], 20)
        path = self.folder / "phone.json"
        path.write_text(json.dumps(tree))
        self.assertEqual(json.loads(run(UI, "audit", path, "--strict", "--pixels").stdout), [])
        tree["story.1.title"]["textHeight"] = tree["story.1.title"]["frame"][3] + 8
        path.write_text(json.dumps(tree))
        result = run(UI, "audit", path, "--strict", check=False)
        self.assertEqual(result.returncode, 1)
        self.assertIn("text-overflow", result.stdout)
        steps.extend([{"key":"page.all"}, {"key":"selectAll"}, {"key":"bulk"}, {"key":"confirm"}])
        tree = self.replay("admin", steps)
        _, y, _, h = tree["page"]["frame"]
        self.assertLessEqual(y+h, tree["notice"]["frame"][1])
        tree = self.replay("admin", steps + [{"key":"empty.action"}])
        self.assertIn("body", tree)
        self.assertFalse(tree["confirm"]["enabled"])

    def test_history(self):
        tape = self.folder / "ime.json"
        tape.write_text(json.dumps([{"key":"new"}, {"focus":"title"}, {"key":"title","preedit":"あ"},
                                    {"key":"title","commit":"日本"}, {"advance":500}]))
        trace = self.folder / "trace.json"
        semantics = self.folder / "semantics.json"
        run(self.folder / "admin", "--snapshot", self.folder / "ime.png", "--trace", trace,
            "--semantics", semantics, "--replay", tape)
        frames = json.loads(trace.read_text())
        self.assertEqual(frames[-1]["clock"], 500)
        self.assertEqual(frames[-1]["created"], 0)
        self.assertGreater(frames[0]["liveBytes"], 0)
        self.assertGreater(frames[0]["liveBlocks"], 0)
        self.assertGreater(frames[0]["semanticBytes"], 0)
        self.assertEqual(frames[-1]["semanticBytes"], 0)
        self.assertTrue(any("title" in frame["composition"] for frame in frames))
        self.assertFalse(frames[-1]["composition"])
        nodes = {item["key"]:item for item in json.loads(semantics.read_text())}
        self.assertIn("title", nodes)
        self.assertNotIn("stories", nodes)
        self.replay("admin", [{"advance":-1}], "invalid time step")

    def test_compact_commands(self):
        self.assertTrue(self.replay("admin", [{"shortcut":"f"}])["search"]["focused"])
        tree = self.replay("admin", [{"width":375,"height":700}, {"shortcut":"k"},
                                     {"chord":"up"}, {"key":"command","value":"","submit":True}])
        self.assertIn("stats.1", tree)
        self.assertNotIn("command", tree)
        expired = self.replay("admin", [{"key":"edit.0"}, {"key":"confirm"}, {"advance":7001}])
        self.assertNotIn("notice", expired)

    def test_commands_and_validation(self):
        tree = self.replay("admin", [{"shortcut": "k"}, {"key": "command", "value": "over", "submit": True}])
        self.assertIn("stats.1", tree)
        tree = self.replay("admin", [{"key": "new"}, {"key": "title", "value": "  "}])
        self.assertFalse(tree["confirm"]["enabled"])
        self.assertIn("title.error", tree)
        tree = self.replay("admin", [{"key": "search", "value": "joao"}])
        self.assertEqual(tree["page.total"]["value"], "1–4 of 4")

    def test_editor_shortcuts_and_search(self):
        tree = self.replay("admin", [{"key":"search", "value":"  sao  FOOD   rita "}])
        self.assertIn("edit.10", tree)
        self.assertEqual(tree["page.total"]["value"], "1–1 of 1")
        self.assertIn("empty", self.replay("admin", [{"key":"search", "value":"SÃO travel Rita"}]))
        selection = [{"key":"review"}, {"key":"check.1"}, {"shortcut":"escape"}]
        tree = self.replay("admin", selection)
        self.assertNotIn("selection", tree)
        self.assertEqual(tree["filter"]["value"], 2)
        tree = self.replay("admin", selection + [{"shortcut":"escape"}])
        self.assertEqual(tree["filter"]["value"], 0)
        tree = self.replay("admin", [{"key":"edit.0"}, {"key":"body","value":"First draft"},
                                     {"shortcut":"s"}, {"key":"edit.0"}])
        self.assertEqual(tree["body"]["value"], "First draft")

    def test_phone_sort_and_saved_view(self):
        phone = [{"width":390, "height":720}]
        steps = phone + [{"key":"page.next"}, {"key":"sort.mobile","value":"3"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["sort.mobile"]["value"], 3)
        self.assertIn("edit.11", tree)
        self.assertEqual(tree["page.total"]["value"], "1–8 of 18")
        save = steps + [{"key":"navigation","value":"7"}, {"key":"title","value":"Reading list"},
                        {"key":"confirm"}, {"key":"navigation","value":"2"}]
        tree = self.replay("admin", save + [{"key":"navigation","value":"7"}])
        self.assertEqual(tree["sort.mobile"]["value"], 3)
        self.assertEqual(tree["page.title"]["value"], "Reading list")
        self.assertNotIn("dialog", tree)
        tree = self.replay("admin", save + [{"key":"navigation","value":"7"},
                                           {"key":"sort.mobile","value":"0"}])
        self.assertEqual(tree["page.title"]["value"], "Stories")

    def test_table_alignment_and_long_view(self):
        for start in [[], [{"key":"settings"}, {"key":"compact"}, {"key":"cancel"}]]:
            tree = self.replay("admin", start)
            self.assertEqual(tree["sort.0"]["frame"][0], tree["edit.0"]["frame"][0])
            self.assertEqual(tree["sort.2"]["frame"][0]+12, tree["story.0.topic"]["frame"][0])
        title = "Coastal walks and local heritage — awaiting editorial review"
        tree = self.replay("admin", [{"width":320,"height":600}, {"key":"navigation","value":"7"},
                                     {"key":"title","value":title}, {"key":"confirm"}])
        self.assertEqual(tree["page.title"]["value"], "Saved")
        self.assertEqual(tree["page.title"]["help"], title)
        self.assertLessEqual(tree["page.title"]["textWidth"],tree["page.title"]["frame"][2])

    def test_queries_and_preferences(self):
        tree = self.replay("admin", [{"key": "filter", "value": "2"}, {"key": "saveView"},
            {"key": "title", "value": "Editorial"}, {"key":"confirm"}, {"key":"stories"}, {"key":"saved"},
            {"key":"columns"}, {"key":"col.2"}, {"key":"cancel"}])
        self.assertEqual(tree["page.total"]["value"], "1–5 of 5")
        self.assertNotIn("sort.2",tree)
        self.assertEqual(tree["saved"]["label"],"Editorial")
        self.assertEqual(tree["filter"]["value"],2)
        tree = self.replay("admin", [{"key": "search", "value": "nonexistent"}])
        self.assertIn("empty", tree)
        self.assertEqual(tree["page.total"]["value"], "0 results")
        self.assertTrue(tree["page.next"]["enabled"] is False)
        tree = self.replay("admin", [{"key":"overview"}, {"key":"stats.1"}])
        self.assertEqual(tree["filter"]["value"],2)
        self.replay("admin", [{"key":"filter","value":"20"}], "invalid menu item")

    def test_inspection(self):
        tree = self.replay("admin", [{"shortcut":"k"}, {"key":"command","value":"sett"},
                                       {"key":"cmd.settings"}, {"key":"dark"}, {"shortcut":"escape"}])
        self.assertEqual(tree["root"]["fill"], "1C2228")
        path = self.folder / "audit.json"
        path.write_text(json.dumps(tree))
        self.assertEqual(json.loads(run(UI, "audit", path, "--strict").stdout), [])
        self.assertEqual(tree["filter"]["role"], "AXPopUpButton")
        self.assertEqual(tree["columns"]["role"], "AXButton")
        self.assertEqual(tree["search"]["role"], "AXTextField")
        self.assertGreater(tree["page.title"]["sampledContrast"], 4.5)
        tree["page.title"]["sampledContrast"] = 1.1
        path.write_text(json.dumps(tree))
        sampled = run(UI, "audit", path, "--strict", "--pixels", check=False)
        self.assertEqual(sampled.returncode, 1)
        self.assertIn("sampled-contrast", sampled.stdout)
        tree["page.title"]["ink"] = "1C2228"
        path.write_text(json.dumps(tree))
        bad = run(UI, "audit", path, "--strict", check=False)
        self.assertEqual(bad.returncode, 1)
        self.assertEqual(json.loads(bad.stdout)[0]["issue"], "contrast")
        tree = self.replay("admin", [{"width":390,"height":844}])
        self.assertIn("navigation",tree)
        self.assertNotIn("rail",tree)
        self.assertLessEqual(sum(tree["new"]["frame"][::2]),390)

    def test_topic_and_undo(self):
        steps = [{"key":"search","value":"São"},{"key":"story.10.topiccell"}]
        tree = self.replay("admin",steps)
        self.assertEqual(tree["search"]["value"],"#food São")
        self.assertEqual(tree["filter.results"]["label"],"1 result")
        tree = self.replay("admin",steps+[{"key":"filters.clear"},{"key":"filters.restore"}])
        self.assertEqual(tree["search"]["value"],"#food São")
        tree = self.replay("admin",steps+[{"key":"story.10.topiccell"}])
        self.assertEqual(tree["search"]["value"],"São")

    def test_author_filter_and_saved_view(self):
        steps = [{"key":"new"}, {"key":"title","value":"An interview with Rita Lopes"},
                 {"key":"confirm"}, {"key":"overview"}, {"key":"author.2"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["page.total"]["value"], "1–4 of 4")
        self.assertNotIn("edit.19", tree)
        self.assertEqual(tree["writer"]["value"], 3)
        self.assertEqual(tree["search"]["value"], "")
        save = steps + [{"key":"filter","value":"1"}, {"key":"search","value":"sao"},
                        {"key":"saveView"}, {"key":"title","value":"Rita's work"},
                        {"key":"confirm"}, {"key":"archive"}, {"key":"saved"}]
        tree = self.replay("admin", save)
        self.assertEqual(tree["writer"]["value"], 3)
        self.assertEqual(tree["page.total"]["value"], "1–1 of 1")
        self.assertIn("edit.10", tree)
        tree = self.replay("admin", save + [{"key":"writer","value":"1"}])
        self.assertIn("empty", tree)
        self.assertEqual(tree["page.title"]["value"], "Stories")
        tree = self.replay("admin", save + [{"shortcut":"escape"}])
        self.assertEqual(tree["writer"]["value"], 0)
        self.assertEqual(tree["page.total"]["value"], "1–8 of 19")

    def test_author_navigation_and_phone(self):
        steps = [{"key":"page.next"}, {"key":"story.10.author"}]
        tree = self.replay("admin", steps)
        self.assertEqual(tree["page.total"]["value"], "1–4 of 4")
        self.assertIn("edit.2", tree)
        narrow = self.replay("admin", steps + [{"width":680,"height":700}])
        self.assertEqual(narrow["search"]["label"], "Search")
        self.assertEqual(narrow["writer"]["frame"][1], narrow["columns"]["frame"][1])
        phone = steps + [{"width":320,"height":600}]
        tree = self.replay("admin", phone)
        self.assertEqual(tree["filter"]["frame"][1], tree["writer"]["frame"][1])
        self.assertEqual(tree["writer"]["value"], 3)
        self.assertLessEqual(sum(tree["sort.mobile"]["frame"][::2]),320)
        tree = self.replay("admin", phone + [{"key":"writer","value":"2"}, {"key":"filter","value":"2"}])
        self.assertEqual(tree["page.total"]["value"], "1–2 of 2")
        self.assertIn("edit.1", tree)

    def test_overview_alignment_and_empty_queue(self):
        phone = self.replay("admin", [{"width":320,"height":600}, {"key":"navigation","value":"1"}])
        self.assertGreater(phone["page.title"]["frame"][2], phone["page.title"]["textWidth"])
        self.assertEqual(phone["new"]["help"], "New story")
        tree = self.replay("admin", [{"key":"overview"}])
        self.assertEqual(tree["reviews"]["frame"][1], tree["authors"]["frame"][1])
        self.assertEqual(tree["stats.1.share"]["value"], "28%")
        steps = [{"key":"review"}, {"key":"page.all"}, {"key":"bulk"}, {"key":"confirm"}, {"key":"overview"}]
        tree = self.replay("admin", steps)
        self.assertIn("reviews.clear", tree)
        self.assertNotIn("reviews.all", tree)
        self.assertEqual(tree["stats.1.share"]["value"], "0%")
        tree = self.replay("admin", steps + [{"key":"new"}])
        self.assertIn("body", tree)

    def test_review_queue(self):
        for steps in [[{"key":"overview"}], [{"width":375,"height":790},{"key":"navigation","value":"1"}]]:
            tree = self.replay("admin", steps + [{"key":"review.1"}])
            self.assertEqual(tree["title"]["value"], "Inside the tea fields of Gorreana")
            changed = self.replay("admin", steps + [{"key":"review.1"}, {"key":"status","value":"0"}, {"key":"confirm"}])
            self.assertNotIn("review.1", changed)
            self.assertIn("stats.1", changed)

    def test_vt(self):
        def chunk(value):
            return {"key":"vt.input","value":value,"submit":True}
        steps = [chunk("hello\x1b[2;4Habc\x1b[1;1HOK"),chunk("\x1b[?1049h\x1b[2Jalt"),
                 chunk("\x1b[?1049l"),chunk("\x1b[3;1H\x1b_Ga=T,f=24,s=1,v=1,i=8,m=1;/w\x1b\\"),
                 chunk("\x1b_Gm=0;AA\x1b\\")]
        tree = self.replay("vt",steps)
        self.assertEqual(tree["vt.output"]["value"],"OKllo\n   abc\n\ufffc")
        self.assertEqual(tree["media"]["value"],"Images 1")
        tree = self.replay("vt",steps+[chunk("\x1b_Ga=d,i=8\x1b\\\x1b_Ga=T,f=100;!!!\x1b\\")])
        self.assertEqual(tree["media"]["value"],"Images 0")

    def test_transcript(self):
        def chunk(value):
            return {"key":"demo.input","value":value,"submit":True}
        tree = self.replay("console", [chunk("\x1b[3"), chunk("2mVela\x1b[0m\n12%\r90%\n"),
                                    chunk("\x1b]8;;https://example.org\x07Help\x1b]8;;\x07")])
        self.assertEqual(tree["demo.output"]["value"], "Vela\n90%\nHelp")
        self.assertEqual(json.loads(tree["links"]["value"])[0]["url"], "https://example.org")
        tree = self.replay("console", [chunk("🌊ABC\b\b\x1b[K")])
        self.assertEqual(tree["demo.output"]["value"], "🌊A")

    def test_catalog(self):
        tree = self.replay("catalog", [{"key":"measure"}, {"key":"bounds/low","value":"98"}])
        self.assertEqual(tree["summary.body"]["value"], "Text checks passed")
        self.assertEqual(tree["limits"]["value"], "80 to 80 words")
        self.assertEqual(tree["bounds/low"]["frame"], tree["bounds/high"]["frame"])
        self.replay("catalog", [{"key":"menu","value":"1"}], "disabled menu item")
        tree = self.replay("catalog", [{"key":"task.trigger"}, {"key":"task/2"}])
        self.assertEqual(tree["summary.body"]["value"], "Publish")
        tree = self.replay("catalog", [{"key":"task.trigger"}, {"chord":"down"}, {"chord":"return"}])
        self.assertEqual(tree["task.trigger"]["label"], "Publish")
        self.assertNotIn("task.menu", tree)
        tree = self.replay("catalog", [{"key":"tab/1"}])
        self.assertEqual(tree["chart"]["dropped"], 0)

    def test_widgets(self):
        tree = self.replay("widgets", [{"key":"menu","value":"1"},{"key":"amount","value":"49"}])
        self.assertEqual(tree["amount"]["value"], 50)
        self.assertEqual(tree["status.detail"]["value"], "Task 2")
        text = "🍃" * 81
        tree = self.replay("widgets", [{"key":"tab/1"}, {"key":"right","value":text}])
        self.assertEqual(tree["left"]["value"],text[:80])
        tree = self.replay("widgets", [{"key":"tab/2"},{"key":"curve","value":"drag 400 20"}])
        self.assertEqual(tree["curve"]["dropped"], 0)
        self.assertEqual(tree["status.detail"]["value"], "drag 400 20")

    def test_window_routing(self):
        tape = self.folder / "pair.json"
        tape.write_text(json.dumps([
            {"key":"add","window":"tools"}, {"key":"add","window":"main"},
            {"shortcut":"i","window":"tools"}, {"shortcut":"return","window":"main"}]))
        run(self.folder / "multi", "--snapshot", self.folder / "pair.png", "--inspect",
            self.folder / "pair-tree.json", "--replay", tape)
        main = json.loads((self.folder / "pair-tree.json").read_text())
        panel = json.loads((self.folder / "pair-tree.window-2.json").read_text())
        self.assertEqual(main["count"]["value"], "Document · 4")
        self.assertEqual(panel["count"]["value"], "Inspector · 4")

    def test_surfaces(self):
        first = self.folder / "first.png"
        result = run(self.folder / "gpu", "--snapshot", first, check=False)
        if "Metal unavailable" in result.stderr:
            self.skipTest("Metal is unavailable on this host")
        self.assertEqual(result.returncode, 0, result.stderr)
        replay = self.folder / "shader.json"
        replay.write_text('[{"key":"test"},{"key":"swap"}]')
        last = self.folder / "last.png"
        run(self.folder / "gpu", "--snapshot", last, "--replay", replay)
        self.assertNotEqual(first.read_bytes(), last.read_bytes())

    def test_app(self):
        output = self.folder / "Test Counter.app"
        cmd = (UI, "app", DESKTOP / "counter.vel", "-o", output, "--id", "org.example.counter")
        run(*cmd)
        self.assertNotEqual(run(*cmd, check=False).returncode, 0)
        run("codesign", "--verify", "--strict", output)
        self.replay(output / "Contents" / "MacOS" / "VelaApp", [{"key": "add"}])

    def test_release_rejects_unsafe_options(self):
        output = self.folder / "Counter.zip"
        cmd = (UI, "release", DESKTOP / "counter.vel", "-o", output, "--id", "org.example.counter",
               "--notary-profile", "unused")
        for identity in ("-", "Apple Development: Example", "Developer ID Application: "):
            result = run(*cmd, "--sign", identity, "--version", "1.0", check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Developer ID Application", result.stderr)
            self.assertFalse(output.exists())
        signed = (*cmd, "--sign", "Developer ID Application: Example (1234567890)")
        result = run(*signed, "--version", "test", check=False)
        self.assertIn("--version", result.stderr)
        self.assertFalse(output.exists())
        output.write_bytes(b"previous")
        result = run(*signed, "--version", "1.0", check=False)
        self.assertIn("already exists", result.stderr)
        self.assertEqual(output.read_bytes(), b"previous")


if __name__ == "__main__":
    unittest.main()
