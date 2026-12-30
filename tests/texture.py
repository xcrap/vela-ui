"""Exercise the selected Qt graphics API and compare the readback after an update."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'portable'))
import qt

app = qt.W.QApplication([])
widget = qt.Canvas(None)
widget.resize(96,96)
widget.picture = "R 126856 0 0 1000 1000"
failed = []
widget.renderFailed.connect(lambda: failed.append(True))
widget.show()
for color in ("126856","AB3344"):
    widget.picture = f"R {color} 0 0 1000 1000"
    widget.update()
    app.processEvents()
    image = widget.grabFramebuffer()
    assert not failed and not image.isNull(), 'Qt GPU unavailable'
    sample = image.pixelColor(image.width()//2,image.height()//2)
    assert sample.name().upper() == '#'+color, sample.name()
print(widget.rhi().backendName(), 'texture checks passed')
widget.close()
