"""Run a native Windows Vela process without WSL or a loopback server."""
import os
from pathlib import Path
import subprocess
from host import Session

os.environ.setdefault("VELA_QT_GPU","Direct3D12")
import qt

def main():
    model = Path(__file__).with_name("model.exe")
    with subprocess.Popen([model], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          creationflags=subprocess.CREATE_NO_WINDOW) as child:
        try:
            qt.run(Session(child,None,"qt"))
        finally:
            child.stdin.close()
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                child.terminate()

if __name__ == "__main__":
    main()
