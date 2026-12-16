"""What browser-use 1.0.12's model-visible page state (AxHelpers.state, its 'ultrafast' observation) shows for the
extended fixture. browser-use attaches to the tab's page target; we give AxHelpers a CDP function backed by a CDP
session on the same page target (Playwright), and print exactly the text state() returns. No LLM."""
import json, sys, time, re
import fixture_ext as fx
from browser_use.ax import AxHelpers

CHROME = r"D:\www876_rebuttal\browsers\chromium-1247\chrome-win64\chrome.exe"
import subprocess, threading, urllib.request, itertools, tempfile
from websockets.sync.client import connect


class CDP:
    """Thread-safe synchronous CDP client on one page target (AxHelpers calls cdp() from a thread pool)."""
    def __init__(self, ws_url):
        self.ws = connect(ws_url, max_size=None); self.ids = itertools.count(1); self.pending = {}; self.lock = threading.Lock()
        threading.Thread(target=self._read, daemon=True).start()
    def _read(self):
        for msg in self.ws:
            m = json.loads(msg)
            if "id" in m and m["id"] in self.pending:
                ev, box = self.pending.pop(m["id"]); box.append(m); ev.set()
    def send(self, method, params):
        i = next(self.ids); ev = threading.Event(); box = []
        self.pending[i] = (ev, box)
        with self.lock: self.ws.send(json.dumps({"id": i, "method": method, "params": params}))
        if not ev.wait(20): raise RuntimeError("timeout " + method)
        m = box[0]
        if "error" in m: raise RuntimeError(str(m["error"]))
        return m["result"]


beacons = fx.start(); time.sleep(0.5)
prof = tempfile.mkdtemp()
proc = subprocess.Popen([CHROME, "--headless=new", "--site-per-process", "--remote-debugging-port=9229",
                         "--user-data-dir=" + prof, "--no-first-run", fx.url(fx.H) + "/"])
time.sleep(4)
tgt = [t for t in json.load(urllib.request.urlopen("http://127.0.0.1:9229/json")) if t["type"] == "page"][0]
version = json.load(urllib.request.urlopen("http://127.0.0.1:9229/json/version"))["Browser"]
c = CDP(tgt["webSocketDebuggerUrl"])
c.send("Page.navigate", {"url": fx.url(fx.H) + "/"}); time.sleep(3)
def cdp(method, session_id=None, **params):
    assert session_id is None
    return c.send(method, params)
ax = AxHelpers(cdp, log=lambda s: None)
time.sleep(2)
try:
    _ = str(ax.state()); time.sleep(1); st = str(ax.state())  # second look, after every frame loaded
except Exception as e:
    st = "STATE ERROR: %r" % e
frames = ax._capture()
out = {"browser": version, "browser_use_version": "1.0.12", "state_text": st,
       "frame_headers": re.findall(r"--- frame (.*?) ---", st),
       "markers_visible": sorted(set(re.findall(r"MARK(NQ|[HPQSDN])", st))),
       "captured_frames": [{"url": f["url"], "n_nodes": len(f["nodes"])} for f in frames],
       "origin_like_strings": sorted(set(re.findall(r"https?://[^\s'\")]+", st))),
       "beacons": beacons}
proc.kill()
import os
open("m_browseruse%s.json" % ("_samesite" if os.environ.get("SAME_SITE") == "1" else ""), "w", encoding="utf-8").write(json.dumps(out, indent=1, ensure_ascii=False))
print(json.dumps({k: v for k, v in out.items() if k != "state_text"}, indent=1))
print("----- state text -----"); print(st)
