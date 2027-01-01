"""Cross-build the native Windows model. Package its Qt host on Windows."""
import argparse
from pathlib import Path
import shutil
import tempfile
from host import build

def export():
    parser = argparse.ArgumentParser()
    parser.add_argument("entry", type=Path)
    parser.add_argument("-o", type=Path, required=True)
    args = parser.parse_args()
    if args.o.exists():
        parser.error("output already exists")
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp)
        exe = build(args.entry.resolve(),stage,"x86_64-windows-gnu")
        out = stage / "windows"
        out.mkdir()
        shutil.copyfile(exe, out/"model.exe")
        for file in ("qt.py","typography.py","gpu.py","host.py","run_windows.py","controls.js","package.cmd"):
            shutil.copyfile(Path(__file__).with_name(file),out/file)
        shutil.copytree(Path(__file__).with_name("shaders"),out/"shaders")
        shutil.copytree(out,args.o)

if __name__ == "__main__":
    export()
