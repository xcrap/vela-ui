"""Use the Qt shaping stack on the host's UI thread, including offscreen replay."""
import json
import math
import os
from functools import lru_cache

_app = None


def application(headless):
    global _app
    if headless:
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    from PySide6.QtWidgets import QApplication
    _app = QApplication.instance() or QApplication([])
    return _app


def boundaries(value):
    from PySide6.QtCore import QTextBoundaryFinder as Finder
    finder = Finder(Finder.Grapheme, value)
    while True:
        end = finder.toNextBoundary()
        if end < 0:
            return
        yield end


@lru_cache(maxsize=256)
def font_for(size, face):
    from PySide6 import QtGui as G
    font = G.QFont()
    if face == 'mono':
        font = G.QFontDatabase.systemFont(G.QFontDatabase.FixedFont)
    elif face.startswith('family:'):
        font.setFamily(face[7:])
    font.setPixelSize(max(1, min(4096, size)))
    if face == 'medium':
        font.setWeight(G.QFont.Medium)
    if face == 'bold':
        font.setBold(True)
    return font, G.QFontMetricsF(font)


def text_service(op, key, value):
    from PySide6 import QtGui as G
    from PySide6.QtCore import Qt
    if op == 'text.register':
        if G.QFontDatabase.addApplicationFont(value) < 0:
            raise ValueError('cannot register font')
        font_for.cache_clear()
        return ''
    arg, _, face = key.partition(' ')
    size = int(arg)
    if op == 'text.prefix':
        if size <= 0:
            return ''
        for n, end in enumerate(boundaries(value), 1):
            if n == size:
                return value.encode('utf-16-le')[:2*end].decode('utf-16-le')
        return value
    style = '' if op in ('text.trim', 'text.wrap', 'text.carets') else face
    if op == 'text.shape':
        face, _, style = face.partition(' ')
    font, metrics = font_for(size, style)
    if op == 'text.ascent':
        return str(math.ceil(metrics.ascent()))
    if op == 'text.trim':
        width = int(face)
        if metrics.horizontalAdvance(value) <= width:
            return value
        if metrics.horizontalAdvance('…') > width:
            return ''
        return metrics.elidedText(value, Qt.ElideRight, width)
    if op in ('text.wrap', 'text.shape', 'text.carets'):
        lines, runs, stops = [], [], []
        base, y = 0, 0
        for paragraph in value.split('\n'):
            data = paragraph.encode('utf-16-le')
            layout = G.QTextLayout(paragraph, font)
            opts = G.QTextOption()
            opts.setWrapMode(G.QTextOption.WrapAtWordBoundaryOrAnywhere)
            layout.setTextOption(opts)
            layout.beginLayout()
            while True:
                line = layout.createLine()
                if not line.isValid():
                    break
                line.setLineWidth(max(1, int(face)))
                start, length = line.textStart(), line.textLength()
                lines.append(data[2*start:2*(start+length)].decode('utf-16-le'))
                if op == 'text.carets':
                    points = []
                    end = start + length
                    for i in range(start, end+1):
                        if layout.isValidCursorPosition(i):
                            x = line.cursorToX(i)[0]
                            points.append(f'{base+i} {round(max(0,x)*64)}')
                    if points:
                        stops.append(' '.join(points)+'\n')
                if op == 'text.shape':
                    for run in line.glyphRuns():
                        runs.append(dict(rtl=run.isRightToLeft(), family=run.rawFont().familyName(),
                                         glyphs=list(run.glyphIndexes()), positions=[[p.x(), p.y()+y] for p in run.positions()],
                                         lineStart=base+start, lineLength=length))
                y += line.height()
            layout.endLayout()
            base += len(data)//2+1
        if op == 'text.carets':
            return ''.join(stops)
        return '\n'.join(lines) if op == 'text.wrap' else json.dumps(runs, separators=(',', ':'))
    width = math.ceil(metrics.horizontalAdvance(value))
    if op in ('measure', 'text.width'):
        return str(width)
    if op == 'text.metrics':
        return json.dumps(dict(width=width, ascent=metrics.ascent(), descent=metrics.descent(),
                               leading=metrics.leading(), capHeight=metrics.capHeight(), xHeight=metrics.xHeight()))
    raise ValueError('unsupported text service')
