"""Optional native Qt host. Drive a local Vela model through its framed event stream."""
import base64
import json
import os
import subprocess
import sys
from functools import lru_cache
from pathlib import Path
from PySide6 import QtCore as C, QtGui as G, QtWidgets as W

_icons = Path(__file__).with_name('controls.js').read_text(encoding='utf-8')
PATHS, _ = json.JSONDecoder().raw_decode(_icons.partition('const paths = ')[2])


@lru_cache(maxsize=256)
def icon(name, ink):
    if name not in PATHS:
        return G.QIcon()
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24">'
           f'<path d="{PATHS[name]}" fill="none" stroke="{ink}" stroke-width="1.75" '
           'stroke-linecap="round" stroke-linejoin="round"/></svg>')
    picture = G.QPixmap()
    picture.loadFromData(svg.encode(), 'SVG')
    return G.QIcon(picture)


class Choice(W.QComboBox):
    ink = '#657584'

    def paintEvent(self, event):
        super().paintEvent(event)
        with G.QPainter(self) as painter:
            icon('chevron.down', self.ink).paint(painter, self.width()-26, (self.height()-16)//2, 16, 16)


def color(raw, fallback='transparent'):
    if len(raw) in (6, 8) and all(ch in '0123456789abcdefABCDEF' for ch in raw):
        return '#' + raw[6:] + raw[:6]
    return dict(accent='#126856', secondary='#657584', surface='#FFFFFF').get(raw, fallback)


def draw(painter, size, picture):
    painter.scale(size.width()/1000, size.height()/1000)
    pen = G.QPen()
    pen.setCosmetic(True)
    pen.setWidthF(1.5)
    pen.setCapStyle(C.Qt.RoundCap)
    pen.setJoinStyle(C.Qt.RoundJoin)
    saved = []
    for line in picture.splitlines():
        fields = line.split()
        if not fields:
            continue
        op = fields[0]
        if op == 'save' and len(saved) < 64:
            painter.save()
            saved.append(G.QPen(pen))
        elif op == 'restore' and saved:
            painter.restore()
            pen = saved.pop()
        elif op in ('width', 'alpha', 'clip', 'stroke'):
            try:
                args = list(map(float,fields[1:]))
                if op == 'width':
                    pen.setWidthF(max(.1,min(256,args[0])))
                elif op == 'alpha':
                    painter.setOpacity(max(0,min(1,args[0])))
                elif op == 'clip' and len(args)==4:
                    painter.setClipRect(C.QRectF(*args), C.Qt.IntersectClip)
                elif op == 'stroke':
                    pen.setCapStyle([C.Qt.FlatCap,C.Qt.RoundCap,C.Qt.SquareCap][int(args[0])])
                    pen.setJoinStyle([C.Qt.MiterJoin,C.Qt.RoundJoin,C.Qt.BevelJoin][int(args[1])])
            except (ValueError, IndexError, OverflowError):
                continue
        elif len(fields) >= 6:
            try:
                a = list(map(float, fields[2:]))
            except ValueError:
                continue
            brush = G.QColor(color(fields[1]))
            path = G.QPainterPath()
            if op == 'E':
                path.addEllipse(*a[:4])
            elif op == 'R':
                path.addRect(*a[:4])
            elif op == 'ring':
                for r in a[2:4]:
                    path.addEllipse(a[0]-r,a[1]-r,2*r,2*r)
            elif op == 'A' and len(a) == 5:
                x,y,r,start,end = a
                rect = C.QRectF(x-r,y-r,2*r,2*r)
                path.arcMoveTo(rect,-start)
                path.arcTo(rect,-start,start-end)
            else:
                path.moveTo(*a[:2])
                if op == 'C' and len(a) == 8:
                    path.cubicTo(*a[2:])
                elif op == 'Q' and len(a) == 6:
                    path.quadTo(*a[2:])
                elif op in ('P','L'):
                    for i in range(2, len(a)-1, 2):
                        path.lineTo(a[i], a[i+1])
                else:
                    continue
            if op in ('C', 'L', 'Q', 'A'):
                pen.setColor(brush)
                painter.strokePath(path, pen)
            else:
                painter.fillPath(path, brush)
    for _ in saved:
        painter.restore()


class Canvas(W.QWidget):
    picture = ''
    def paintEvent(self, event):
        with G.QPainter(self) as painter:
            painter.setRenderHint(G.QPainter.Antialiasing)
            draw(painter, self.size(), self.picture)


# Keep the ordinary widget backend for headless hosts and older Qt versions.
gpu_api = os.environ.get('VELA_QT_GPU')
if gpu_api:
    from gpu import GpuCanvas, frame

    class Canvas(GpuCanvas):
        def __init__(self, parent):
            super().__init__(parent, os.environ['VELA_QT_GPU'], draw)


class Surface(W.QWidget):
    def __init__(self, session):
        super().__init__()
        self.session = session
        self.nodes, self.kinds, self.timers = {}, {}, {}
        self.keys = []
        self.menus = {}
        self.jobs = {}
        self.modal = ''
        self.painting = True
        state = session.state
        self.setMinimumSize(*state.get('minimum',(state['width'],state['height'])))
        self.resize(state['width'],state['height'])
        self.render()

    def send(self, action, key='', value=''):
        if self.painting:
            return
        self.session.event(action=action, key=key, value=str(value),
                           width=self.width(), height=self.height())
        self.render()

    def resizeEvent(self, event):
        if not self.painting:
            self.send(4)

    def panel(self, op, key, value):
        if op == 'alert':
            ok = W.QMessageBox.question(self, self.windowTitle(), value) == W.QMessageBox.Yes
            self.send(2, key, int(ok))
        else:
            choose = W.QFileDialog.getOpenFileName if op == 'open' else W.QFileDialog.getSaveFileName
            self.send(15, key, choose(self, self.windowTitle(), value)[0])

    def start_job(self, key, value):
        process = C.QProcess(self)
        self.jobs[key] = process
        framed = self.session.fifo is None
        greeting = b'@vela 7:service11:task.input\n0:\n'
        if framed:
            def assign():
                message = b'1' + value.encode('ascii')
                process.write(len(message).to_bytes(4, 'little') + message)
                process.closeWriteChannel()
            process.started.connect(assign)
        else:
            process.setStandardInputFile(C.QProcess.nullDevice())
        process.setStandardErrorFile(C.QProcess.nullDevice())

        def finish(success):
            if self.jobs.get(key) is not process:
                return
            self.jobs.pop(key)
            self.session.jobs.discard(key)
            result = bytes(process.readAllStandardOutput())
            if framed:
                success = success and result.startswith(greeting)
                result = result[len(greeting):]
            result = result.strip()
            process.deleteLater()
            if value.startswith('t'):
                valid = (success and result.startswith(b't') and len(result) <= 8193 and len(result)%2 and
                         all(c in b'0123456789abcdef' for c in result[1:]))
            else:
                valid = success and len(result) <= 19 and result.isdigit()
            self.send(18, key, result.decode('ascii') if valid else 'failed')

        def guard():
            if process.bytesAvailable() > (8194 if value.startswith('t') else 32) + (len(greeting) if framed else 0):
                process.kill()

        process.readyReadStandardOutput.connect(guard)
        process.finished.connect(lambda code,status: finish(code == 0 and status == C.QProcess.NormalExit))
        process.errorOccurred.connect(lambda error: finish(False) if error == C.QProcess.FailedToStart else None)
        process.start(str(self.session.process.args[0]), [] if framed else ['--vela-ui-work',value])

    def stop_job(self, key):
        process = self.jobs.pop(key,None)
        if process:
            process.kill()
            process.waitForFinished(1000)
            process.deleteLater()

    def closeEvent(self, event):
        if self.session.state.get('closing') and not self.session.state.get('closed'):
            event.ignore()
            self.send(17, '', 'window')
            return
        if not self.session.state.get('closed'):
            self.session.event(action=5)
        for key in list(self.jobs):
            self.stop_job(key)
        for timer in self.timers.values():
            timer.stop()
        self.timers.clear()
        event.accept()

    def eventFilter(self, widget, event):
        if event.type() not in (C.QEvent.KeyPress, C.QEvent.KeyRelease) or not widget.isEnabled():
            return False
        key, style = widget.velaKeys
        chord = G.QKeySequence(event.keyCombination()).toString(G.QKeySequence.PortableText).lower()
        chord = chord.replace('meta+', 'cmd+')
        if chord.endswith('esc'):
            chord += 'ape'
        if event.type() == C.QEvent.KeyRelease:
            chord = 'release+' + chord
        if chord not in style['keys'].split():
            return False
        if not event.isAutoRepeat() or style.get('repeat') != '0':
            self.send(13, key, chord)
        return style.get('bubble') != '1'

    def make(self, parent, node):
        kind, key = node['kind'], node['key']
        if kind in ('action', 'primary', 'button') or 'click' in node['style']:
            widget = W.QPushButton(parent)
            widget.clicked.connect(lambda: self.send(0, key))
        elif kind in ('checkbox', 'toggle', 'radio'):
            widget = W.QRadioButton(parent) if kind == 'radio' else W.QCheckBox(parent)
            widget.clicked.connect(lambda checked: self.send(1, key, int(checked)))
        elif kind in ('type', 'title', 'label', 'caption', 'icon', 'image'):
            widget = W.QLabel(parent)
            widget.setTextFormat(C.Qt.PlainText)
        elif kind in ('search', 'field', 'password'):
            widget = W.QLineEdit(parent)
            if kind == 'search':
                widget.addAction(icon('magnifyingglass', '#7A8996'), W.QLineEdit.LeadingPosition)
            if kind == 'password':
                widget.setEchoMode(W.QLineEdit.Password)
            widget.textEdited.connect(lambda t: self.send(1, key, t))
            widget.returnPressed.connect(lambda: self.send(2, key, widget.text()))
        elif kind == 'editor':
            widget = W.QPlainTextEdit(parent)
            widget.textChanged.connect(lambda: self.send(1, key, widget.toPlainText()))
        elif kind in ('select', 'choice', 'segments', 'menu'):
            widget = Choice(parent)
            widget.activated.connect(lambda i: self.send(8 if kind == 'menu' else 1, key, i))
        elif kind == 'slider':
            widget = W.QSlider(C.Qt.Horizontal, parent)
            widget.valueChanged.connect(lambda x: self.send(1, key, x))
        elif kind in ('progress', 'spinner', 'meter'):
            widget = W.QProgressBar(parent)
            widget.setTextVisible(False)
        elif kind == 'scroll':
            widget = W.QScrollArea(parent)
            widget.setFrameShape(W.QFrame.NoFrame)
            widget.viewport().setAutoFillBackground(False)
            widget.setWidget(W.QFrame())
            widget.widget().setAutoFillBackground(False)
            widget.setHorizontalScrollBarPolicy(C.Qt.ScrollBarAlwaysOff)
            if node['value'] == 'virtual':
                widget.verticalScrollBar().valueChanged.connect(
                    lambda x: self.send(6, key, round(x * getattr(widget, 'logicalScale', 1))))
        elif kind == 'canvas':
            widget = W.QFrame(parent) if gpu_api else Canvas(parent)
        else:
            widget = W.QFrame(parent)
        widget.setObjectName('node')
        return widget

    def patch(self, widget, n):
        s, kind, value, title = n['style'], n['kind'], n['value'], n['title']
        article = (kind == 'editor' and n['disabled'] and s.get('reading')
                   and isinstance(self.nodes.get(n['parent']), W.QScrollArea))
        if sys.platform != 'darwin' and kind == 'action' and n['shortcut']:
            title = title.replace('⌘', 'Ctrl+')
        if 'modal' in s:
            widget.setProperty('dismiss', s.get('dismiss',''))
        if s.get('keys'):
            widget.velaKeys = (n['key'], s)
            widget.installEventFilter(self)
        elif hasattr(widget, 'velaKeys'):
            widget.removeEventFilter(self)
            del widget.velaKeys
        top, height = n['y'], n['h']
        parent = self.nodes.get(n['parent'])
        if isinstance(parent, W.QScrollArea) and getattr(parent, 'logicalScale', 1) > 1:
            scroll = parent.verticalScrollBar().value()
            start = top - (round(scroll * parent.logicalScale) - scroll)
            top = max(0, min(start, 8000000))
            height = max(0, min(start + height, 8000000) - top)
        widget.setGeometry(n['x'], top, n['w'], height)
        widget.setToolTip(n['tip'] if sys.platform == 'darwin' else n['tip'].replace('⌘', 'Ctrl+'))
        widget.setAccessibleName(s.get('label',title) or n['key'])
        widget.setEnabled(not n['disabled'])
        ink = color(n['tint'], '#FFFFFF' if kind == 'primary' or self.session.state['theme'] == 2 else '#17222B')
        if isinstance(widget, W.QAbstractButton):
            glyph = icon(s.get('sort') or value, ink) if kind == 'action' else G.QIcon()
            widget.setIcon(glyph)
            widget.setIconSize(C.QSize(17,17))
            widget.setText('' if s.get('text') == 'hidden' and not glyph.isNull() else title.replace('&','&&'))
            if isinstance(widget, W.QCheckBox):
                widget.setTristate(value == '-1')
                widget.setCheckState({'-1':C.Qt.PartiallyChecked,'1':C.Qt.Checked}.get(value,C.Qt.Unchecked))
            elif isinstance(widget, W.QRadioButton):
                widget.setChecked(value == '1')
        elif kind == 'image':
            widget.clear()
            widget.setAlignment(C.Qt.AlignCenter)
            pixmap = G.QPixmap()
            if value.startswith(('data:image/png;base64,', 'data:image/svg+xml;base64,')):
                if widget.property('source') != value:
                    data = base64.b64decode(value.partition(',')[2], validate=True)
                    if not pixmap.loadFromData(data):
                        raise ValueError('cannot decode sprite')
                    widget.setProperty('source', value)
                    widget.sourcePixmap = pixmap
                pixmap = widget.sourcePixmap
                if not widget.size().isEmpty():
                    widget.setPixmap(pixmap.scaled(widget.size(), C.Qt.KeepAspectRatio, C.Qt.SmoothTransformation))
            else:
                widget.setText(title)
        elif isinstance(widget, W.QLabel):
            widget.setText(title)
            widget.setWordWrap('lines' in s)
            widget.setAlignment(C.Qt.AlignCenter if s.get('text') == 'center' else C.Qt.AlignVCenter | C.Qt.AlignLeft)
        elif isinstance(widget, W.QLineEdit):
            widget.setPlaceholderText(title)
            if kind != 'password' and widget.text() != value:
                widget.setText(value)
        elif isinstance(widget, W.QPlainTextEdit):
            widget.setVerticalScrollBarPolicy(C.Qt.ScrollBarAlwaysOff if article else C.Qt.ScrollBarAsNeeded)
            if widget.toPlainText() != value:
                widget.setPlainText(value)
        elif isinstance(widget, W.QComboBox):
            # QAccessibleComboBox uses the current item for both name and value.
            widget.setAccessibleDescription(s.get('label', ''))
            widget.ink = ink
            widget.clear()
            widget.addItems((value if kind == 'menu' else title).split('\n'))
            widget.setCurrentIndex(-1 if kind == 'menu' else int(value))
            for ix,bit in enumerate(s.get('disabledItems','')):
                widget.model().item(ix).setEnabled(bit!='1')
            widget.setPlaceholderText(title)
        elif isinstance(widget, W.QScrollArea):
            extent = max(n['h'], n['extent'])
            physical = min(extent, 8000000) if value == 'virtual' else extent
            widget.logicalScale = (extent-n['h'])/(physical-n['h']) if physical < extent else 1
            widget.widget().resize(n['w'], physical)
        elif isinstance(widget, Canvas):
            widget.picture = value
            widget.update()
        elif isinstance(widget, (W.QSlider, W.QProgressBar)):
            widget.setRange(0, 0 if kind == 'spinner' else 100)
            widget.setValue(int(float(value or 0)))
        bg = color(n['fill'], {'primary':'#126856','divider':'#849099'}.get(kind, 'transparent'))
        edge = color(s.get('border',''), '#ABB5BE' if kind in ('field','search','select','segments','editor','button') else 'transparent')
        font = int(s.get('points',value if kind == 'title' else 14))
        if s.get('reading'):
            edge, font = 'transparent', 16
        corner = int(s.get('radius','0'))
        weight = 700 if s.get('face') == 'bold' or kind == 'title' else 500
        align = 'text-align:left;padding-left:8px;' if s.get('text') == 'left' else ''
        if isinstance(widget, W.QLineEdit):
            align = 'padding:0 8px;'
        if isinstance(widget, Choice):
            align = 'padding-left:9px;padding-right:24px;'
        hover = color(s.get('hover',''), '#20809090')
        if bg != 'transparent' and G.QColor(hover).alpha() < 255:
            hover = G.QColor(bg).lighter(115).name()
        if gpu_api:
            widget.decoration = (bg,edge,corner,value if kind == 'canvas' else '')
            bg = edge = 'transparent'
        border = 0 if kind == 'scroll' and value == 'virtual' else 1
        widget.setStyleSheet(f'#node{{color:{ink};background-color:{bg};border:{border}px solid {edge};'
                             f'border-radius:{corner}px;font-size:{font}px;font-weight:{weight};{align}}}'
                             f'QPushButton#node:hover{{background:{hover};}}'
                             'QPushButton#node:disabled{color:#85919a;}'
                             'QComboBox#node::drop-down{width:0;border:0;} QComboBox#node::down-arrow{image:none;}'
                             'QLineEdit#node:focus,QComboBox#node:focus,QPlainTextEdit#node:focus{border-color:#339781;}')
        if isinstance(widget, W.QCheckBox):
            widget.setStyleSheet(widget.styleSheet() + ' QCheckBox::indicator{width:14px;height:14px;border:1px solid #9cacba;border-radius:4px;} QCheckBox::indicator:checked,QCheckBox::indicator:indeterminate{background:#126856;}')
        widget.show()
        if article:
            # QPlainTextDocumentLayout reports line counts for the document
            # but pixel heights for individual wrapped blocks.
            doc = widget.document()
            block = doc.begin()
            height = 2 * (doc.documentMargin() + widget.frameWidth())
            while block.isValid():
                height += doc.documentLayout().blockBoundingRect(block).height()
                block = block.next()
            widget.resize(widget.width(), max(widget.height(), int(height + 1)))
            page = widget.parentWidget()
            page.resize(page.width(), max(page.height(), widget.y() + widget.height()))
        widget.raise_()

    def render(self):
        state = self.session.state
        if state.get('closed'):
            self.close()
            return
        self.painting = True
        self.setWindowTitle(state['title'])
        keep = {n['key'] for n in state['nodes']}
        self.modal = next((n['key'] for n in state['nodes'] if 'modal' in n['style']), '')
        for shortcut in self.keys:
            shortcut.setEnabled(False)
            shortcut.deleteLater()
        self.keys.clear()
        for key in self.nodes.keys() - keep:
            self.nodes[key].hide()
            self.nodes.pop(key).deleteLater()
            self.kinds.pop(key)
        for n in state['nodes']:
            key = n['key']
            parent = self.nodes[n['parent']] if n['parent'] else self
            if isinstance(parent, W.QScrollArea):
                parent = parent.widget()
            if self.kinds.get(key) != n['kind']:
                if key in self.nodes:
                    self.nodes[key].hide()
                    self.nodes[key].deleteLater()
                self.nodes[key] = self.make(parent, n)
                self.kinds[key] = n['kind']
            widget = self.nodes[key]
            if widget.parentWidget() is not parent:
                widget.setParent(parent)
            self.patch(widget, n)
        modal = self.nodes.get(self.modal)
        bound = set()
        for n in state['nodes']:
            widget = self.nodes[n['key']]
            if modal and widget != modal and not (modal.isAncestorOf(widget) or widget.isAncestorOf(modal)):
                widget.setEnabled(False)
            if n['shortcut'] and widget.isEnabled() and isinstance(widget, W.QAbstractButton):
                chord = {'return':'Return', 'escape':'Escape'}.get(n['shortcut'], 'Ctrl+'+n['shortcut'])
                bound.add(n['shortcut'])
                self.shortcut(chord, widget.click)
        if modal:
            if 'escape' not in bound and modal.property('dismiss') not in ('2', '3'):
                self.shortcut('Escape', lambda: self.send(7, self.modal, 'escape'))
        else:
            for chord, key in state['bindings'].items():
                if chord not in bound:
                    self.shortcut('Ctrl+'+chord, lambda k=key: self.send(13,k))
        for op, key, value in state['effects']:
            if op == 'focus' and key in self.nodes:
                self.nodes[key].setFocus()
            elif op == 'scroll' and key in self.nodes:
                self.nodes[key].verticalScrollBar().setValue(round(int(value)/self.nodes[key].logicalScale))
            elif op in ('cancel','after','frame'):
                if key in self.timers:
                    self.timers.pop(key).stop()
                if op != 'cancel':
                    timer = self.timers[key] = C.QTimer()
                    timer.setSingleShot(op == 'after')
                    timer.timeout.connect(lambda k=key,a=3 if op=='after' else 16: self.send(a,k))
                    timer.start(int(value) if op == 'after' else max(4,1000//max(1,int(value))))
            elif op == 'task.start':
                self.start_job(key, value)
            elif op == 'task.cancel':
                self.stop_job(key)
            elif op == 'menu':
                entries = value.split('\n')
                if key in self.menus:
                    self.removeAction(self.menus[key].menuAction())
                    self.menus.pop(key).deleteLater()
                menu = self.menus[key] = W.QMenu(entries[0], self)
                for i, caption in enumerate(entries[1:]):
                    menu.addAction(caption).triggered.connect(lambda checked=False,k=key,n=i: self.send(8,k,n))
                self.addAction(menu.menuAction())
                self.setContextMenuPolicy(C.Qt.ActionsContextMenu)
            elif op in ('open', 'saveAs', 'alert'):
                C.QTimer.singleShot(0, lambda op=op,k=key,v=value: self.panel(op,k,v))
            elif op == 'fullscreen':
                self.showNormal() if self.isFullScreen() else self.showFullScreen()
        if gpu_api:
            frame(self,state['nodes'],gpu_api,draw)
        self.painting = False

    def shortcut(self, chord, callback):
        shortcut = G.QShortcut(G.QKeySequence(chord), self)
        shortcut.activated.connect(callback)
        self.keys.append(shortcut)


class Pipe:
    """Drive a Linux Vela executable via a child process, including wsl.exe."""
    def __init__(self, proc):
        self.proc = proc
        self.state = json.loads(proc.stdout.readline())

    def event(self, **args):
        self.proc.stdin.write(json.dumps(args).encode() + b'\n')
        self.proc.stdin.flush()
        self.state = json.loads(self.proc.stdout.readline())


def run(session):
    app = W.QApplication.instance() or W.QApplication([])
    surface = Surface(session)
    surface.show()
    app.exec()


if __name__ == '__main__':
    if len(sys.argv) < 2:
        raise SystemExit('expected a child command, e.g. wsl.exe .../ui pipe .../desktop/admin.vel')
    with subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        try:
            run(Pipe(child))
        finally:
            child.terminate()
