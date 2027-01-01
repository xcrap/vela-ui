"""Registry, frame analysis and shared shaping contracts."""
import json
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import unittest

PACKAGE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PACKAGE/'portable'))
import registry
from frame_profile import profile


class Engine(unittest.TestCase):
    def test_registry(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            before = path/'desktop.vel'
            before.write_text('custom')
            with self.assertRaises(ValueError):
                registry.install(['button','reactive'], path)
            self.assertEqual(list(path.iterdir()), [before])
            self.assertEqual(before.read_text(), 'custom')
            before.unlink()
            added = registry.install(registry.COMPONENTS, path)
            for name in ('desktop','layout','kit','reactive','textstyle','window'):
                self.assertIn(name+'.vel', added)
            self.assertEqual(registry.install(['button','table'], path), [])

    def test_stats(self):
        rows = [dict(frame=i, layoutMicros=i, mountMicros=i*1000, frameMicros=i*1001,
                     reusedLayout=i%2, liveBlocks=101-i) for i in range(1,101)]
        for i, row in enumerate(rows):
            row['coalescedTicks'] = i % 2
            if i:
                row['eventToMountMicros'] = i*1000
        report = profile(rows, 100)
        self.assertEqual(report['coalescedTicks'], 50)
        self.assertEqual(report['eventToMountMicros']['samples'], 99)
        self.assertEqual(report['reusedLayouts'], 50)
        self.assertEqual(report['mountMicros']['overruns'], 90)
        self.assertEqual(report['frameMicros']['overruns'], 91)
        self.assertEqual(report['layoutMicros']['p99'], 99)
        self.assertEqual(report['slowestFrames'][0]['frame'], 100)
        self.assertEqual(report['liveBlocks'], dict(peak=100,last=1))
        for bad in ([], [{}], [dict(mountMicros=float('nan'))]):
            with self.assertRaises(ValueError):
                profile(bad, 60)

    def verify_runs(self, value):
        runs = json.loads(value)
        self.assertEqual({bool(run['rtl']) for run in runs}, {False, True})
        self.assertGreater(len({run['lineStart'] for run in runs}), 1)
        for run in runs:
            self.assertTrue(run['family'])
            self.assertGreater(run['lineLength'], 0)
            self.assertEqual(len(run['glyphs']), len(run['positions']))
            self.assertTrue(all(len(pos) == 2 for pos in run['positions']))

    @unittest.skipUnless(platform.system() == 'Darwin', 'Core Text requires macOS')
    def test_native(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            subprocess.run([PACKAGE/'ui','run',PACKAGE/'desktop/shape_test.vel','--snapshot',
                            path/'runs.png','--inspect',path/'tree.json'], check=True, timeout=90)
            self.verify_runs(json.loads((path/'tree.json').read_text())['runs']['label'])

    @unittest.skipUnless(platform.system() == 'Darwin', 'AppKit requires macOS')
    def test_worker(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            subprocess.run([PACKAGE/'ui','run',PACKAGE/'desktop/tasks_test.vel','--snapshot',
                            path/'jobs.png','--inspect',path/'tree.json'], check=True, timeout=90)
            self.assertEqual(json.loads((path/'tree.json').read_text())['result']['label'], '4999950000')

    def test_qt(self):
        from importlib.util import find_spec
        if not find_spec('PySide6'):
            self.skipTest('PySide6 unavailable')
        result = subprocess.check_output([sys.executable,'-B',PACKAGE/'portable/host.py',
                                          'replay',PACKAGE/'desktop/shape_test.vel'], timeout=90)
        self.verify_runs(json.loads(result)['nodes'][0]['title'])


if __name__ == '__main__':
    unittest.main()
