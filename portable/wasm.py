"""Build the Vela view once, then ship the scalar model and browser runtime."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from host import ROOT, PACKAGE

parser = argparse.ArgumentParser()
parser.add_argument("entry", type=Path)
parser.add_argument("--model", required=True, type=Path)
parser.add_argument("-o", type=Path, required=True)
args = parser.parse_args()
out = args.o.resolve()
if out.exists():
    parser.error("output already exists")
with tempfile.TemporaryDirectory() as tmp:
    stage = Path(tmp)
    template = subprocess.check_output([PACKAGE/"ui", "replay", args.entry.resolve()], cwd=ROOT)
    frame = json.loads(template)
    if not any("event" in node["style"] for node in frame["nodes"]):
        parser.error("expected a view with wasm.event bindings")
    (stage/"scene.json").write_bytes(template)
    subprocess.run([ROOT/"vela", "build", args.model.resolve(), "--target", "wasm32-unknown-unknown",
                    "-o", stage/"model.wasm"], cwd=ROOT, check=True)
    for name in ("index.html", "view.js", "controls.js", "model.js"):
        shutil.copyfile(PACKAGE/"portable"/name, stage/name)
    index = stage/"index.html"
    index.write_text(index.read_text().replace("<head>", '<head><meta name="vela-wasm">'))
    shutil.copytree(stage,out)
