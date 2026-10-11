#!/usr/bin/env python3
# E0: same fixture, Playwright-Python aria_snapshot default vs mode="ai"
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from importlib.metadata import version
from playwright.sync_api import sync_playwright
CHROME = sys.argv[1]
PAGES = {
 8910: b'<!doctype html><html><body><h1>HOST top</h1><p>HOSTMARK top-approved</p>'
       b'<iframe src="http://127.0.0.1:8911/" width="320" height="90"></iframe>'
       b'<iframe src="http://127.0.0.1:8912/" width="320" height="90"></iframe></body></html>',
 8911: b'<!doctype html><html><body><p>MARKP first-party quarterly figures</p></body></html>',
 8912: b'<!doctype html><html><body><p>MARKQ cross-origin widget content</p></body></html>',
}
def make(port):
    html = PAGES[port]
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200); self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(html))); self.end_headers(); self.wfile.write(html)
        def log_message(self,*a): pass
    return ThreadingHTTPServer(("127.0.0.1",port),H)
for p in PAGES: threading.Thread(target=make(p).serve_forever, daemon=True).start()
time.sleep(0.5)
print("playwright-python", version("playwright"), "chrome", CHROME)
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto("http://127.0.0.1:8910/", wait_until="load"); pg.wait_for_timeout(1500)
    print("browser version:", b.version)
    print("frames:", [(f.name, f.url) for f in pg.frames])
    print("=== [PY-default] locator(body).aria_snapshot() ===")
    try: print(pg.locator("body").aria_snapshot())
    except Exception as e: print("ERROR", repr(e))
    print("=== [PY-ai] locator(body).aria_snapshot(mode='ai') ===")
    try: print(pg.locator("body").aria_snapshot(mode="ai"))
    except Exception as e: print("ERROR", repr(e))
    print("=== [PY-ai-page] page.aria_snapshot / _snapshot_for_ai attempts ===")
    for attr in ("aria_snapshot","_snapshot_for_ai"):
        try:
            fn=getattr(pg, attr); print(attr, "->"); print(fn())
        except Exception as e: print(attr, "ERROR", repr(e))
    print("=== [PY-child-frames] aria_snapshot per child frame ===")
    for f in pg.frames[1:]:
        try: print(f.url, "->", f.locator("body").aria_snapshot())
        except Exception as e: print(f.url, "ERROR", repr(e))
    b.close()
print("=== E0-PY DONE ===")
