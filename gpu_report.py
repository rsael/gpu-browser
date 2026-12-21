"""Asks the desktop Chrome (over its debug port) which GPU WebGL and WebGPU use. Standard library only."""
import base64, json, os, socket, struct, urllib.request
JS = """(async()=>{const g=document.createElement('canvas').getContext('webgl2');let r='none';
if(g){const e=g.getExtension('WEBGL_debug_renderer_info');r=g.getParameter(e?e.UNMASKED_RENDERER_WEBGL:g.RENDERER)}
let w='none';try{const a=await navigator.gpu?.requestAdapter();if(a){await a.requestDevice();w=[a.info.vendor,a.info.architecture,a.info.isFallbackAdapter?'(software fallback)':'','device ok'].join(' ')}}catch(x){w=String(x)}
return 'WEBGL='+r+' | WEBGPU='+w})()"""
def ws(url):
    host, path = url[5:].split("/", 1); h, p = host.split(":")
    s = socket.create_connection((h, int(p)), 10)
    s.send(f"GET /{path} HTTP/1.1\r\nHost: {host}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {base64.b64encode(os.urandom(16)).decode()}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
    buf = b""
    while b"\r\n\r\n" not in buf: buf += s.recv(4096)
    return s, buf.split(b"\r\n\r\n", 1)[1]
def send(s, obj):
    d = json.dumps(obj).encode(); m = os.urandom(4); n = len(d)
    hdr = bytes([0x81, 0x80 | n]) if n < 126 else bytes([0x81, 0xFE]) + struct.pack(">H", n)
    s.send(hdr + m + bytes(b ^ m[i % 4] for i, b in enumerate(d)))
def recv(s, buf):
    def need(k):
        nonlocal buf
        while len(buf) < k: buf += s.recv(65536)
    need(2); n = buf[1] & 127; o = 2
    if n == 126: need(4); n = struct.unpack(">H", buf[2:4])[0]; o = 4
    elif n == 127: need(10); n = struct.unpack(">Q", buf[2:10])[0]; o = 10
    need(o + n); return json.loads(buf[o:o + n]), buf[o + n:]
t = urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9222/json/new?https://example.com", method="PUT"), timeout=10)
tab = json.load(t); __import__("time").sleep(5); s, buf = ws(tab["webSocketDebuggerUrl"])
send(s, {"id": 1, "method": "Runtime.evaluate", "params": {"expression": JS, "awaitPromise": True, "userGesture": True}})
while True:
    msg, buf = recv(s, buf)
    if msg.get("id") == 1: print("desktop_chrome:", msg["result"]["result"].get("value", msg)); break
urllib.request.urlopen(f"http://127.0.0.1:9222/json/close/{tab['id']}", timeout=5)
