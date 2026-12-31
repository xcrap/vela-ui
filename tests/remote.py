"""Loopback only. Requires aiohttp and the native UI adapter."""
import asyncio
from pathlib import Path
import shutil
import subprocess
import tempfile
from aiohttp import web

PACKAGE = Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
PROBE = '''import desktop
import terminal
import window

fn main() {
    window.open("Remote transport test", 420, 320)?
    invalid = terminal.connect("plain", "ws://example.invalid/")
    if invalid.ok { fail("accepted insecure transport") }
    terminal.connect("probe", arg(1))?
    window.after("timeout", 5000)
    while true {
        e = window.wait()?
        if e.key == "timeout" { fail("missing terminal response") }
        if e.key != "probe" { continue }
        if e.value == "ready" {
            terminal.resize("probe", 92, 30)?
            terminal.paste("probe", "olá")?
            terminal.keyPress("probe", "up")?
        } else if e.value == "done" {
            terminal.close("probe")?
            break
        } else { fail("unexpected screen " + e.value) }
    }
}
'''


async def run(binary):
    resized = asyncio.Event()
    received = []

    async def stream(request):
        socket = web.WebSocketResponse()
        await socket.prepare(request)
        await socket.send_bytes(b'\x00{"cursor":24}')
        await socket.send_str('\x1b[?2004hready')
        while len(received) < 4:
            msg = await socket.receive(timeout=5)
            if msg.type != web.WSMsgType.TEXT:
                break
            received.append(msg.data)
        await asyncio.wait_for(resized.wait(),5)
        await socket.send_bytes(b'\x1b[2J\x1b[Hdone')
        await socket.close()
        return socket

    async def resize(request):
        assert await request.json() == {"size":{"rows":30,"cols":92}}
        resized.set()
        return web.Response(status=204)

    app = web.Application()
    app.router.add_get('/api/pty/42/connect',stream)
    app.router.add_put('/api/pty/42',resize)
    runner = web.AppRunner(app)
    await runner.setup()
    site = web.TCPSite(runner,'127.0.0.1',0)
    await site.start()
    url = f'ws://127.0.0.1:{runner.addresses[0][1]}/api/pty/42/connect'
    try:
        proc = await asyncio.create_subprocess_exec(binary,url)
        try:
            assert await asyncio.wait_for(proc.wait(),10) == 0
        finally:
            if proc.returncode is None:
                proc.kill()
                await proc.wait()
        assert received == ['\x1b[200~','olá','\x1b[201~','\x1b[A'], received
        assert resized.is_set()
    finally:
        await runner.cleanup()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as work:
        folder = Path(work)
        for source in (PACKAGE/'desktop').glob('*.vel'):
            shutil.copyfile(source,folder/source.name)
        main = folder/'probe.vel'
        main.write_text(PROBE,encoding='utf-8')
        binary = folder/'probe'
        subprocess.run([ROOT/'vela','build',main,'--package','ui','-o',binary],cwd=ROOT,check=True)
        asyncio.run(run(binary))
        print('VT websocket, bracketed paste, cursor key, HTTP resize and close passed')
