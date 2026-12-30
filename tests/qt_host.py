"""Exercise the standard I/O bridge and real Qt controls, entirely offscreen."""
import os
from pathlib import Path
import subprocess
import sys

os.environ['QT_QPA_PLATFORM'] = 'offscreen'
PACKAGE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PACKAGE/'portable'))
import qt

with subprocess.Popen([PACKAGE/'ui', 'pipe', PACKAGE/'desktop/admin.vel'],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
    try:
        app = qt.W.QApplication([])
        window = qt.Surface(qt.Pipe(process))
        window.show()
        app.processEvents()
        window.nodes['check.0'].click()
        window.nodes['selectAll'].click()
        window.nodes['bulk'].click()
        assert not window.nodes['stories'].isEnabled()
        window.nodes['confirm'].click()
        assert 'empty' in window.nodes
        window.nodes['notice.undo'].click()
        assert window.nodes['page.total'].text() == '1–8 of 18'
        window.nodes['new'].click()
        window.nodes['title'].textEdited.emit("Vela 🌊")
        window.nodes['confirm'].click()
        assert window.nodes['edit.19'].text() == "Vela 🌊"
        window.close()
        print("Qt workflows passed")
    finally:
        process.terminate()
