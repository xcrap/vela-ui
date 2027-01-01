"""Run a resumable tasks_test model using the Windows Qt transport."""
import os
from pathlib import Path
import subprocess
import sys
os.environ.setdefault('QT_QPA_PLATFORM','offscreen')
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'portable'))
from host import Session
import qt
from PySide6.QtTest import QTest

app = qt.W.QApplication([])
with subprocess.Popen([sys.argv[1]],stdin=subprocess.PIPE,stdout=subprocess.PIPE) as proc:
    try:
        session = Session(proc,None,'qt')
        window = qt.Surface(session)
        window.show()
        for _ in range(500):
            if window.nodes['result'].text() == '4999950000':
                break
            QTest.qWait(20)
        assert window.nodes['result'].text() == '4999950000'
        assert not session.jobs and not window.jobs
        window.close()
        assert proc.wait(timeout=5) == 0
        print('Framed Qt task completion and cancellation passed')
    finally:
        if proc.poll() is None:
            proc.terminate()
