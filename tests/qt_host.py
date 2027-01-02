"""Exercise a Vela process and Qt controls. Use the offscreen plugin by default."""
import os
from pathlib import Path
import subprocess
import sys

os.environ.setdefault('QT_QPA_PLATFORM', 'offscreen')
PACKAGE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PACKAGE/'portable'))
import qt
from PySide6.QtTest import QTest

native = os.environ.get('VELA_WINDOWS_MODEL')
if native:
    from host import Session
command_line = [native] if native else [PACKAGE/'ui', 'pipe', PACKAGE/'desktop/admin.vel']
with subprocess.Popen(command_line,
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
    try:
        app = qt.W.QApplication([])
        window = qt.Surface(Session(process,None) if native else qt.Pipe(process))
        window.show()
        assert QTest.qWaitForWindowExposed(window, 5000)
        assert app.platformName() == os.environ['QT_QPA_PLATFORM']
        if qt.gpu_api:
            QTest.qWait(120)
            assert window.scene.draws and len(window.scene.picture)>10
            assert window.nodes['bodyList'].widget().scene.draws
            assert not window.scene.grabFramebuffer().isNull()
        assert not window.nodes['columns'].icon().isNull()
        assert len({window.nodes[k].height() for k in ('columns','search','writer','filter')}) == 1
        writer = qt.G.QAccessible.queryAccessibleInterface(window.nodes['writer'])
        assert writer.text(qt.G.QAccessible.Description) == 'Filter by author'
        assert writer.text(qt.G.QAccessible.Value) == 'All authors'
        status = qt.G.QAccessible.queryAccessibleInterface(window.nodes['filter'])
        assert status.text(qt.G.QAccessible.Description) == 'Status'
        assert status.text(qt.G.QAccessible.Value) == 'All statuses'
        QTest.mouseClick(window.nodes['commands'], qt.C.Qt.LeftButton)
        command = window.nodes['command']
        QTest.keyClick(command, qt.C.Qt.Key_Down)
        QTest.keyClick(command, qt.C.Qt.Key_Return)
        assert 'command' not in window.nodes and 'title' not in window.nodes
        window.nodes['commands'].click()
        QTest.keyClicks(window.nodes['command'], 'overview')
        QTest.keyClick(window.nodes['command'], qt.C.Qt.Key_Return)
        assert 'stats.1' in window.nodes
        assert window.nodes['stats.1.share'].text() == '28%'
        window.nodes['author.2'].click()
        assert window.nodes['page.total'].text() == '1–4 of 4'
        assert window.nodes['search'].text() == ''
        window.nodes['filters.clear'].click()
        assert window.nodes['page.total'].text() == '1–8 of 18'
        window.nodes['stories'].click()
        window.nodes['check.0'].click()
        window.nodes['selectAll'].click()
        window.nodes['bulk'].click()
        assert not window.nodes['stories'].isEnabled()
        window.nodes['confirm'].click()
        assert 'empty' in window.nodes
        window.nodes['notice.undo'].click()
        assert window.nodes['page.total'].text() == '1–8 of 18'
        window.nodes['new'].click()
        QTest.keyClicks(window.nodes['title'], 'Vela ')
        commit = qt.G.QInputMethodEvent()
        commit.setCommitString('🌊')
        app.sendEvent(window.nodes['title'], commit)
        QTest.keyClicks(window.nodes['body'], 'Studio notes')
        window.nodes['confirm'].click()
        assert window.nodes['edit.19'].text() == "Vela 🌊"
        window.nodes['edit.19'].click()
        assert window.nodes['body'].toPlainText() == 'Studio notes'
        QTest.keyClicks(window.nodes['body'], 'More')
        edited = window.nodes['body'].toPlainText()
        window.nodes['cancel'].click()
        assert 'discard' in window.nodes
        window.nodes['keep'].click()
        assert window.nodes['body'].toPlainText() == edited
        window.nodes['cancel'].click()
        window.nodes['discard'].click()
        window.nodes['edit.19'].click()
        assert window.nodes['body'].toPlainText() == 'Studio notes'
        window.nodes['cancel'].click()
        window.resize(320, 680)
        QTest.qWait(120)
        assert 'navigation' in window.nodes and 'rail' not in window.nodes
        assert window.width() == 320
        window.nodes['edit.19'].click()
        assert window.nodes['body'].toPlainText() == 'Studio notes'
        article = 'Maré alta. ' * 100 + '\n\nFim.'
        window.nodes['body'].setPlainText(article)
        window.nodes['mode'].activated.emit(1)
        QTest.qWait(50)
        assert window.nodes['read.time'].text() == '2 min read'
        assert window.nodes['preview.status'].text() == 'Draft'
        assert window.nodes['dirty'].text() == 'Unsaved'
        preview = window.nodes['preview.copy']
        assert preview.toPlainText() == article
        assert preview.height() > window.nodes['preview'].height()
        assert preview.verticalScrollBar().maximum() == 0
        assert window.nodes['preview'].verticalScrollBar().maximum() > 0
        window.close()
        print(app.platformName(), "Qt workflows passed")
    finally:
        process.stdin.close()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.terminate()

if not native:
    with subprocess.Popen([PACKAGE/'ui', 'pipe', PACKAGE/'desktop/million.vel'],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
        try:
            window = qt.Surface(qt.Pipe(process))
            window.show()
            assert QTest.qWaitForWindowExposed(window, 5000)
            scroller = window.nodes['rows']
            bar = scroller.verticalScrollBar()
            assert bar.maximum() == 8000000 - scroller.viewport().height()
            bar.setValue(bar.maximum())
            app.processEvents()
            last = window.nodes['row.999999']
            assert last.text() == 'Row 1000000' and last.height() == 24
            assert last.y() + last.height() == 8000000 and len(window.nodes) < 32
            bar.setValue(0)
            app.processEvents()
            assert window.nodes['row.0'].y() == 0
            window.close()
            print(app.platformName(), 'million-row round trip passed')
        finally:
            process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.terminate()

if not native and sys.platform != 'win32':
    import tempfile
    from host import build, Session
    for name, expected in [('tasks_test','4999950000'), ('text_worker','Reviewed São Jorge\nשלום 🌊')]:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            executable = build(PACKAGE/f'desktop/{name}.vel',path)
            fifo = path/'events'
            os.mkfifo(fifo,0o600)
            with subprocess.Popen([executable,fifo], stdout=subprocess.PIPE) as proc:
                try:
                    session = Session(proc, fifo, 'qt')
                    window = qt.Surface(session)
                    window.show()
                    for _ in range(250):
                        if window.nodes['result'].text() == expected:
                            break
                        QTest.qWait(20)
                    assert window.nodes['result'].text() == expected
                    assert not session.jobs and not window.jobs
                    window.close()
                    assert proc.wait(timeout=5) == 0
                    print(app.platformName(), 'worker result and cancellation passed')
                finally:
                    if proc.poll() is None:
                        proc.terminate()

if not native:
    with subprocess.Popen([PACKAGE/'ui', 'pipe', PACKAGE/'desktop/sprites.vel'],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            sprites = qt.Surface(qt.Pipe(proc))
            for key, ratio in (('wide', 2), ('tall', 0.5)):
                picture = sprites.nodes[key].pixmap()
                assert not picture.isNull()
                assert picture.width()/picture.height() == ratio
            print('Qt embedded PNG and SVG passed')
        finally:
            if proc.poll() is None:
                proc.terminate()
