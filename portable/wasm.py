"""Export a complete Vela program or an explicit scalar model and static layout."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from host import ROOT, PACKAGE, build

parser = argparse.ArgumentParser()
parser.add_argument("entry", type=Path)
parser.add_argument("--model", type=Path)
parser.add_argument("-o", type=Path, required=True)
args = parser.parse_args()
out = args.o.resolve()
if out.exists():
    parser.error("output already exists")
with tempfile.TemporaryDirectory() as tmp:
    stage = Path(tmp)
    if args.model:
        template = subprocess.check_output([PACKAGE/"ui", "replay", args.entry.resolve()], cwd=ROOT)
        frame = json.loads(template)
        if not any("event" in node["style"] for node in frame["nodes"]):
            parser.error("expected a view with wasm.event bindings")
        (stage/"scene.json").write_bytes(template)
        subprocess.run([ROOT/"vela", "build", args.model.resolve(), "--target", "wasm32-unknown-unknown",
                        "-o", stage/"model.wasm"], cwd=ROOT, check=True)
        script="model.js"
    else:
        script="application.js"
        with tempfile.TemporaryDirectory() as sources:
            executable=build(args.entry.resolve(),Path(sources),"wasm32-vela")
            shutil.copyfile(executable,stage/"model.wasm")
    shutil.copyfile(PACKAGE/"portable"/script,stage/"model.js")
    for name in ("index.html", "view.js", "controls.js"):
        shutil.copyfile(PACKAGE/"portable"/name, stage/name)
    index = stage/"index.html"
    index.write_text(index.read_text().replace("<head>", '<head><meta name="vela-wasm">'))
    shutil.copytree(stage,out)
