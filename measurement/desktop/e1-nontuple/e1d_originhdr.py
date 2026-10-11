#!/usr/bin/env python3
# E1d: server-side ground truth — each frame POSTs to its own server; server records the HTTP Origin header.
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright
CHROME=sys.argv[1]; T,P,Q=8910,8911,8912; SEEN=[]
TOP=(f'<!doctype html><html><body><h1>HOST top</h1><p>HOSTMARK top-approved</p>'
     f'<iframe name="P" src="http://127.0.0.1:{P}/"></iframe><iframe name="Q" src="http://127.0.0.1:{Q}/"></iframe>'
     f'<iframe name="S" sandbox="allow-scripts" src="http://127.0.0.1:{P}/?s=1"></iframe>'
     f'<iframe name="D" srcdoc="&lt;p&gt;MARKD&lt;/p&gt;"></iframe>'
     f'<iframe name="N" src="http://127.0.0.1:{P}/nest"></iframe></body></html>').encode()
def page_for(port,path):
    if port==P and path.startswith("/nest"): return (f'<!doctype html><body><p>MARKN</p><iframe name="NQ" src="http://127.0.0.1:{Q}/?n=1"></iframe></body>').encode()
    if port==T: return TOP
    return b'<!doctype html><body><p>MARK</p></body>'
def make(port):
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            html=page_for(port,self.path); self.send_response(200); self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(html))); self.end_headers(); self.wfile.write(html)
        def do_POST(self):
            n=int(self.headers.get("Content-Length","0")); body=self.rfile.read(n).decode()
            SEEN.append({"server":port,"path":self.path,"Origin":self.headers.get("Origin"),"Referer":self.headers.get("Referer"),"body":body})
            self.send_response(200); self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Content-Length","2"); self.end_headers(); self.wfile.write(b"ok")
        def do_OPTIONS(self):
            self.send_response(204); self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Access-Control-Allow-Headers","*"); self.end_headers()
        def log_message(self,*a): pass
    return ThreadingHTTPServer(("127.0.0.1",port),H)
for p in (T,P,Q): threading.Thread(target=make(p).serve_forever,daemon=True).start()
time.sleep(0.5)
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME,headless=True,args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto(f"http://127.0.0.1:{T}/",wait_until="load"); pg.wait_for_timeout(1500)
    print("browser", b.version)
    for f in pg.frames:
        try:
            r=f.evaluate("""async (name) => { const r = await fetch(location.href.startsWith('about:') ? 'http://127.0.0.1:8910/beacon' : location.href, {method:'POST', body:'frame='+name+';self.origin='+self.origin+';location.origin='+location.origin}); return r.status; }""", f.name)
            print(f"  frame={f.name!r} url={f.url} POST status={r}")
        except Exception as e: print(f"  frame={f.name!r} url={f.url} ERROR {repr(e)[:120]}")
    pg.wait_for_timeout(800); b.close()
print("=== server-side records (Origin header = browser's own statement of the requesting document's origin) ===")
for s in SEEN: print(" ", json.dumps(s))
print("=== E1d DONE ===")
