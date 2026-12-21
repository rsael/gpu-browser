"""Small control service on localhost:8090 (behind the login): open a URL in Chrome, see/extend the shutdown timer.
Also the watchdog: deletes this pod (stops billing) after TTL_MIN, or after IDLE_MIN with nobody watching."""
import html, json, os, threading, time, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
T0 = time.time()
deadline = T0 + float(os.environ.get("TTL_MIN", "60")) * 60
IDLE = float(os.environ.get("IDLE_MIN", "15")) * 60
last_seen = T0
POD, KEY = os.environ.get("RUNPOD_POD_ID"), os.environ.get("RUNPOD_API_KEY")

def viewers():  # open stream connections into Selkies (8081) / noVNC (6080); Caddy keeps no idle ones (keepalive off)
    n = 0
    for f in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            for line in open(f).read().splitlines()[1:]:
                p = line.split()
                if p[3] == "01" and p[1].rsplit(":", 1)[1] in ("1F91", "17C0"): n += 1
        except OSError: pass
    return n

def state():
    now = time.time()
    return {"left_min": round((deadline - now) / 60, 1), "idle_left_min": round((last_seen + IDLE - now) / 60, 1),
            "viewers": viewers(), "can_self_delete": bool(POD and KEY), "uptime_min": round((now - T0) / 60, 1)}

def shutdown(reason):
    open("/status/shutdown.txt", "w").write(f"{time.ctime()} {reason}\n")
    q = json.dumps({"query": 'mutation{podTerminate(input:{podId:"%s"})}' % POD}).encode()
    for _ in range(5):
        try:
            urllib.request.urlopen(urllib.request.Request("https://api.runpod.io/graphql", q,
                {"Content-Type": "application/json", "Authorization": f"Bearer {KEY}"}), timeout=30); return
        except Exception as e: open("/status/shutdown.txt", "a").write(f"retry: {e}\n"); time.sleep(10)

def watchdog():
    global last_seen
    while True:
        time.sleep(15)
        if viewers(): last_seen = time.time()
        if not (POD and KEY): continue
        if time.time() > deadline: shutdown("time limit reached"); return
        if time.time() > last_seen + IDLE: shutdown(f"no viewer for {IDLE/60:.0f} min"); return

PAGE = """<!doctype html><meta name=viewport content="width=device-width"><title>GPU browser</title>
<style>body{font:16px system-ui;max-width:640px;margin:40px auto;padding:0 16px}input{width:100%%;font-size:16px;padding:8px}button{font-size:16px;margin:6px 6px 0 0}</style>
<h2>GPU browser</h2><form action=/control/open><input name=url placeholder="Paste your game URL" autofocus><button>Open in cloud Chrome</button></form>
<p>Shuts down in <b>%s min</b>, or after <b>%s min</b> with no one watching. %s</p>
<p><a href=/control/extend?min=30><button>+30 min</button></a><a href=/control/extend?min=60><button>+60 min</button></a></p>
<p><a href=/>Open the stream</a> · <a href=/novnc>Fallback stream (noVNC)</a> · <a href=/status/gpu.txt>GPU report</a></p>"""

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def reply(self, code, body, ctype="text/html"):
        b = body.encode(); self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        global deadline
        u = urllib.parse.urlparse(self.path); q = dict(urllib.parse.parse_qsl(u.query))
        if u.path == "/control/open" and q.get("url"):
            url = q["url"].strip()
            if "://" not in url: url = "https://" + url
            try:
                urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9222/json/new?" + urllib.parse.quote(url, safe=""), method="PUT"), timeout=10)
                self.send_response(302); self.send_header("Location", "/"); self.end_headers()
            except Exception as e: self.reply(500, f"could not open: {html.escape(str(e))}", "text/plain")
        elif u.path == "/control/extend":
            deadline = max(deadline, time.time()) + float(q.get("min", "30")) * 60
            if q.get("json"): self.reply(200, json.dumps(state()), "application/json")
            else: self.send_response(302); self.send_header("Location", "/control"); self.end_headers()
        elif u.path == "/control/state": self.reply(200, json.dumps(state()), "application/json")
        else:
            s = state(); note = "" if s["can_self_delete"] else "<b>(self-shutdown unavailable here: use the launcher's down command)</b>"
            self.reply(200, PAGE % (s["left_min"], s["idle_left_min"], note))

threading.Thread(target=watchdog, daemon=True).start()
ThreadingHTTPServer(("127.0.0.1", 8090), H).serve_forever()
