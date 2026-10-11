#!/usr/bin/env python3
# E4: genuinely CROSS-SITE fixture on stock Chromium (localhost / 127.0.0.1 / 127.0.0.2 are distinct sites).
# Measures: page-session Page.getFrameTree membership, per-frame CDP session availability (OOPIF), per-frame
# securityOrigin via own session, self.origin via document evaluation (D4), snapshots, top-session AX markers.
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright
CHROME=sys.argv[1]
T=("localhost",8920); P=("127.0.0.1",8921); Q=("127.0.0.2",8922)
def url(h): return f"http://{h[0]}:{h[1]}"
TOP=(f'<!doctype html><html><body><h1>HOST top</h1><p>HOSTMARK top-approved</p>'
     f'<iframe name="P" src="{url(P)}/" width="320" height="60"></iframe>'
     f'<iframe name="Q" src="{url(Q)}/" width="320" height="60"></iframe>'
     f'<iframe name="S" sandbox="allow-scripts" src="{url(P)}/?s=1" width="320" height="60"></iframe>'
     f'<iframe name="D" srcdoc="&lt;p&gt;MARKD srcdoc inherited&lt;/p&gt;" width="320" height="60"></iframe>'
     f'<iframe name="N" src="{url(P)}/nest" width="320" height="120"></iframe></body></html>').encode()
def page_for(port, path):
    if port==P[1] and path.startswith("/nest"): return (f'<!doctype html><body><p>MARKN-outer first-party nest</p><iframe name="NQ" src="{url(Q)}/?n=1" width="300" height="50"></iframe></body>').encode()
    if port==P[1] and path.startswith("/?s="): return b'<!doctype html><body><p>MARKS sandboxed same-url</p></body>'
    if port==P[1]: return b'<!doctype html><body><p>MARKP first-party quarterly figures</p></body>'
    if port==Q[1]: return b'<!doctype html><body><p>MARKQ cross-origin widget content</p></body>'
    return TOP
def make(host,port):
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            html=page_for(port,self.path); self.send_response(200); self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(html))); self.end_headers(); self.wfile.write(html)
        def log_message(self,*a): pass
    return ThreadingHTTPServer((host,port),H)
for h in (T,P,Q): threading.Thread(target=make("0.0.0.0" if h[0]=="localhost" else h[0], h[1]).serve_forever, daemon=True).start()
time.sleep(0.5)
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto(url(T)+"/", wait_until="load"); pg.wait_for_timeout(2500)
    print("browser", b.version, "fixture sites:", url(T), url(P), url(Q))
    top=pg.context.new_cdp_session(pg); top.send("Page.enable")
    listed=[]
    def walk(n,d=0):
        f=n["frame"]; listed.append(f.get("name","")); print("  "*d+f"[page-session tree] name={f.get('name','')!r} url={f.get('url')} securityOrigin={f.get('securityOrigin')!r}")
        for c in n.get("childFrames",[]): walk(c,d+1)
    print("=== page-session Page.getFrameTree ==="); walk(top.send("Page.getFrameTree")["frameTree"])
    try:
        tg=top.send("Target.getTargets")["targetInfos"]; print("=== Target.getTargets ==="); [print(f"  type={t.get('type')} url={t.get('url')}") for t in tg if t.get("type") in ("page","iframe")]
    except Exception as e: print("targets ERROR", e)
    print("=== per-frame: own CDP session? securityOrigin (own session) | self.origin (document evaluate, D4) | in page tree ===")
    for f in pg.frames:
        own="in-process"; so="-"
        try:
            s=pg.context.new_cdp_session(f); own="OOPIF (own session)"; fr=s.send("Page.getFrameTree")["frameTree"]["frame"]; so=fr.get("securityOrigin"); s.detach()
        except Exception as e: own="in-process (no own session)"
        try: selfo=f.evaluate("() => self.origin")
        except Exception as e: selfo="ERROR"
        print(f"  name={f.name!r} url={f.url} | {own} | CDP securityOrigin={so!r} | self.origin={selfo!r} | in page tree={f.name in listed}")
    top.send("Accessibility.enable"); ax=top.send("Accessibility.getFullAXTree")["nodes"]
    marks=sorted({n["name"]["value"] for n in ax if isinstance(n.get("name"),dict) and "MARK" in n["name"].get("value","")})
    print("=== top-session AX markers:", marks)
    print("=== aria_snapshot default ==="); print(pg.locator("body").aria_snapshot())
    print("=== aria_snapshot ai ==="); s=pg.locator("body").aria_snapshot(mode="ai"); print(s); print("URL/host strings in ai snapshot:", any(x in s for x in ["127.0.0","localhost","http:"]))
    b.close()
print("=== E4 DONE ===")
