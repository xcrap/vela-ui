"""Exercise the selected Qt graphics API and compare the readback after an update."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'portable'))
import qt

app = qt.W.QApplication([])
from PySide6.QtTest import QTest
window = qt.W.QWidget()
window.resize(96,96)
widget = qt.Canvas(window)
widget.resize(96,96)
widget.picture = "R 126856 0 0 1000 1000"
failed = []
widget.renderFailed.connect(lambda: failed.append(True))
window.show()
assert QTest.qWaitForWindowExposed(window, 5000)
QTest.qWait(100)
for color in ("126856","AB3344"):
    widget.picture = f"R {color} 0 0 1000 1000"
    widget.update()
    QTest.qWait(50)
    image = widget.grabFramebuffer()
    assert not failed and not image.isNull(), 'Qt GPU unavailable'
    sample = image.pixelColor(image.width()//2,image.height()//2)
    assert sample.name().upper() == '#'+color, sample.name()
widget.picture = """R 126856 0 0 1000 1000
save
clip 0 0 500 1000
E DDAA00 100 100 800 800
restore
ring 111111 500 500 300 380
width 3
L FFFFFF 0 100 1000 100"""
widget.update()
QTest.qWait(50)
image = widget.grabFramebuffer()
def sample(x,y):
    return image.pixelColor(round(x*image.width()),round(y*image.height())).name().upper()
assert widget.draws >= 3, widget.draws
assert sample(.42,.5) == '#DDAA00'
assert sample(.58,.5) == '#126856'
assert sample(.84,.5) == '#111111'
assert sample(.5,.10) == '#FFFFFF'
print(widget.rhi().backendName(), 'GPU draw, clip, path and update checks passed')
window.close()
