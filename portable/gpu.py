"""Qt flattens curves and QRhi draws the resulting triangle batches."""
from array import array
from pathlib import Path
from PySide6 import QtCore as C, QtGui as G, QtWidgets as W


def triangles(path):
    # Split the outline at its vertices. Pairs of crossings delimit filled
    # spans for odd-even paths, including holes such as a ring's inner edge.
    edges, rows = [], set()
    for polygon in path.simplified().toSubpathPolygons():
        points = [(p.x(), p.y()) for p in polygon]
        for (x,y),(u,v) in zip(points, points[1:] + points[:1]):
            if y == v:
                continue
            rows.update((y,v))
            edges.append((min(y,v), max(y,v), x, y, (u-x)/(v-y)))
    rows = sorted(rows)
    edges.sort(reverse=True)
    active = []
    for top,bottom in zip(rows, rows[1:]):
        while edges and edges[-1][0] <= top:
            active.append(edges.pop())
        active = [edge for edge in active if edge[1] > top]
        spans = [(x+(top-y)*k,x+(bottom-y)*k) for _,_,x,y,k in active]
        spans.sort(key=sum)
        for (a,b),(c,d) in zip(spans[::2],spans[1::2]):
            yield from ((a,top),(b,bottom),(c,top),(c,top),(b,bottom),(d,bottom))


class Mesh:
    def __init__(self, size, up):
        self.vertices = array('f')
        self.scale_x = 2/size.width()
        self.scale_y = 2/size.height()
        self.up = up
        self.origin = C.QPointF()
        self.stack = []
        self.clip = C.QRectF(0,0,size.width(),size.height())
        self.opacity = 1

    def scale(self, x, y):
        self.transform = G.QTransform.fromTranslate(self.origin.x(),self.origin.y()).scale(x,y)

    def save(self):
        self.stack.append((self.clip, self.opacity))

    def restore(self):
        self.clip, self.opacity = self.stack.pop()

    def setClipRect(self, rect, mode):
        self.clip = self.clip.intersected(self.transform.mapRect(rect))

    def setOpacity(self, alpha):
        self.opacity = alpha

    def strokePath(self, path, pen):
        self.emit(G.QPainterPathStroker(pen).createStroke(self.transform.map(path)), pen.color())

    def fillPath(self, path, color):
        self.emit(self.transform.map(path),color)

    def emit(self, path, color):
        if not self.clip.contains(path.boundingRect()):
            bounds = G.QPainterPath()
            bounds.addRect(self.clip)
            path = path.intersected(bounds)
        r,g,b,a = color.getRgbF()
        a *= self.opacity
        for x,y in triangles(path):
            v = y*self.scale_y-1
            self.vertices.extend((x*self.scale_x-1, -v if self.up else v, r*a,g*a,b*a,a))


def shader(suffix, stage):
    data = (Path(__file__).with_name('shaders') / ('canvas.' + suffix + '.qsb')).read_bytes()
    source = G.QShader.fromSerialized(data)
    if not source.isValid():
        raise ValueError('invalid canvas shader')
    return G.QRhiShaderStage(stage, source)


class GpuCanvas(W.QRhiWidget):
    picture = ''
    draws = 0
    def __init__(self, parent, api, draw):
        super().__init__(parent)
        self.setApi(self.Api[api])
        self.draw_picture = draw
        self.last = None
        self.pipeline = self.buffer = self.bindings = None

    def releaseResources(self):
        for resource in (self.pipeline,self.buffer,self.bindings):
            if resource:
                resource.destroy()
        self.pipeline = self.buffer = self.bindings = None

    def initialize(self, command):
        self.releaseResources()
        self.last = None
        rhi = self.rhi()
        self.bindings = rhi.newShaderResourceBindings()
        self.bindings.setBindings([])
        if not self.bindings.create():
            raise RuntimeError('canvas shader bindings failed')
        attr = G.QRhiVertexInputAttribute
        layout = G.QRhiVertexInputLayout()
        layout.setBindings([G.QRhiVertexInputBinding(24)])
        layout.setAttributes([attr(0,0,attr.Format.Float2,0), attr(0,1,attr.Format.Float4,8)])
        pipeline = self.pipeline = rhi.newGraphicsPipeline()
        stage = G.QRhiShaderStage.Type
        pipeline.setShaderStages([shader('vert',stage.Vertex),shader('frag',stage.Fragment)])
        pipeline.setVertexInputLayout(layout)
        blend = G.QRhiGraphicsPipeline.TargetBlend()
        blend.enable = True
        pipeline.setTargetBlends([blend])
        pipeline.setShaderResourceBindings(self.bindings)
        pipeline.setRenderPassDescriptor(self.renderTarget().renderPassDescriptor())
        pipeline.setSampleCount(self.renderTarget().sampleCount())
        if not pipeline.create():
            raise RuntimeError('canvas pipeline failed')

    def render(self, command):
        try:
            self.paint_mesh(command)
        except Exception:
            import traceback
            traceback.print_exc()
            self.renderFailed.emit()

    def paint_mesh(self, command):
        rhi = self.rhi()
        if self.pipeline is None:
            return
        size = self.renderTarget().pixelSize()
        key = self.picture,size
        if key == self.last:
            return
        mesh = Mesh(size, rhi.isYUpInNDC())
        self.draw_picture(mesh,size,self.picture)
        data = mesh.vertices.tobytes()
        if data and (not self.buffer or self.buffer.size() < len(data)):
            if self.buffer:
                self.buffer.deleteLater()
            self.buffer = rhi.newBuffer(G.QRhiBuffer.Type.Dynamic, G.QRhiBuffer.UsageFlag.VertexBuffer,
                                        max(4096, len(data)))
            if not self.buffer.create():
                raise RuntimeError('vertex buffer allocation failed')
        batch = rhi.nextResourceUpdateBatch()
        if data:
            batch.updateDynamicBuffer(self.buffer,0,data)
        command.beginPass(self.renderTarget(),G.QColor(0,0,0,0),G.QRhiDepthStencilClearValue(1,0),batch)
        if data:
            command.setGraphicsPipeline(self.pipeline)
            command.setViewport(G.QRhiViewport(0,0,size.width(),size.height()))
            command.setShaderResources(self.bindings)
            command.setVertexInput(0,[(self.buffer,0)])
            command.draw(len(mesh.vertices)//6)
            self.draws += 1
        command.endPass()
        self.last = key


    def set_scene(self, draw, scroll):
        # One retained batch per window, modal layer and scrolling viewport.
        # Native widgets above the mesh own focus, input and accessible text.
        self.draw_picture = self.encode
        self.setAttribute(C.Qt.WA_TransparentForMouseEvents)
        self.draw = draw
        self.scroll = scroll
        self.picture = ()
        self.items = []
        if scroll:
            scroll.verticalScrollBar().valueChanged.connect(self.sync)

    def sync(self):
        if self.scroll:
            self.move(0,self.scroll.verticalScrollBar().value())
            self.resize(self.scroll.viewport().size())
        else:
            self.setGeometry(self.parentWidget().rect())
        visible = []
        for widget in self.items:
            if not widget.isHidden():
                rect = C.QRect(widget.mapTo(self.parentWidget(),C.QPoint())-self.pos(),widget.size())
                if rect.intersects(self.rect()):
                    visible.append((rect,widget.decoration))
        self.picture = tuple(visible)
        self.lower()
        self.show()
        self.update()

    def encode(self, mesh, size, items):
        ratio = size.width()/max(1,self.width())
        for rect,(bg,edge,radius,picture) in items:
            box = C.QRectF(*(x*ratio for x in rect.getRect()))
            mesh.clip = box
            mesh.opacity = 1
            shape = G.QPainterPath()
            shape.addRoundedRect(box,radius*ratio,radius*ratio)
            if bg != 'transparent':
                mesh.emit(shape,G.QColor(bg))
            if picture:
                mesh.origin = box.topLeft()
                self.draw(mesh,box.size(),picture)
            if edge != 'transparent':
                mesh.emit(G.QPainterPathStroker(G.QPen(G.QColor(edge),2*ratio)).createStroke(shape),G.QColor(edge))


def frame(surface, nodes, api, draw):
    # Reparenting and scrolling can change a node's layer between frames.
    layers = {}
    for n in nodes:
        widget = surface.nodes[n['key']]
        parent = widget.parentWidget()
        if 'modal' in n['style']:
            parent = widget
        scroll = None
        while parent is not surface and parent is not surface.nodes.get(surface.modal):
            if parent.parentWidget() and isinstance(parent.parentWidget().parentWidget(), W.QScrollArea):
                scroll = parent.parentWidget().parentWidget()
                break
            parent = parent.parentWidget()
        if not hasattr(parent,'scene'):
            parent.scene = GpuCanvas(parent,api,draw)
            parent.scene.set_scene(draw,scroll)
        layers.setdefault(parent.scene,[]).append(widget)
    for layer,widgets in layers.items():
        layer.items = widgets
        layer.sync()
