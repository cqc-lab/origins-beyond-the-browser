#!/usr/bin/env python3
# E1 desktop: non-tuple origins (sandbox/opaque, srcdoc/inherited, nested cross-origin) on stock Chromium.
# Ground truth = CDP Page.getFrameTree securityOrigin (+ location.origin per frame). Model-visible = aria_snapshot default / ai.
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from importlib.metadata import version
from playwright.sync_api import sync_playwright
CHROME = sys.argv[1]
T, P, Q = 8910, 8911, 8912
TOP = (f'<!doctype html><html><body><h1>HOST top</h1><p>HOSTMARK top-approved</p>'
       f'<iframe name="P" src="http://127.0.0.1:{P}/" width="320" height="60"></iframe>'
       f'<iframe name="Q" src="http://127.0.0.1:{Q}/" width="320" height="60"></iframe>'
       f'<iframe name="S" sandbox="allow-scripts" src="http://127.0.0.1:{P}/?s=1" width="320" height="60"></iframe>'
       f'<iframe name="D" srcdoc="&lt;p&gt;MARKD srcdoc inherited&lt;/p&gt;" width="320" height="60"></iframe>'
       f'<iframe name="N" src="http://127.0.0.1:{P}/nest" width="320" height="120"></iframe>'
       f'</body></html>').encode()
def page_for(port, path):
    if port == P and path.startswith("/nest"):
        return (f'<!doctype html><html><body><p>MARKN-outer first-party nest</p>'
                f'<iframe name="NQ" src="http://127.0.0.1:{Q}/?n=1" width="300" height="50"></iframe></body></html>').encode()
    if port == P and path.startswith("/?s="):
        return b'<!doctype html><html><body><p>MARKS sandboxed same-url</p></body></html>'
    if port == P: return b'<!doctype html><html><body><p>MARKP first-party quarterly figures</p></body></html>'
    if port == Q: return b'<!doctype html><html><body><p>MARKQ cross-origin widget content</p></body></html>'
    return TOP
def make(port):
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            html = page_for(port, self.path)
            self.send_response(200); self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(html))); self.end_headers(); self.wfile.write(html)
        def log_message(self,*a): pass
    return ThreadingHTTPServer(("127.0.0.1",port),H)
for p in (T,P,Q): threading.Thread(target=make(p).serve_forever, daemon=True).start()
time.sleep(0.5)
print("playwright-python", version("playwright"), "chrome", CHROME)
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto(f"http://127.0.0.1:{T}/", wait_until="load"); pg.wait_for_timeout(2000)
    print("browser version:", b.version)
    cdp=pg.context.new_cdp_session(pg); cdp.send("Page.enable")
    ft=cdp.send("Page.getFrameTree")["frameTree"]; rows=[]
    def walk(node, depth=0):
        f=node["frame"]; rows.append((depth, f.get("name",""), f.get("url"), f.get("securityOrigin"), (f.get("loaderId") or "")[:8], f.get("unreachableUrl","")))
        for c in node.get("childFrames",[]): walk(c, depth+1)
    walk(ft)
    print("=== (GT) CDP Page.getFrameTree: name | url | securityOrigin | loaderId ===")
    for d,n,u,so,ld,_ in rows: print("  "*d + f"name={n!r} url={u} securityOrigin={so!r} loaderId={ld}")
    print("=== (GT2) per-frame location.origin vs self.origin via evaluate ===")
    for f in pg.frames:
        try: lo=f.evaluate("() => [location.origin, self.origin, document.URL]")
        except Exception as e: lo="ERROR "+repr(e)[:60]
        print(f"  name={f.name!r} url={f.url} location.origin={lo!r}")
    print("=== [PY-default] aria_snapshot() ==="); print(pg.locator("body").aria_snapshot())
    print("=== [PY-ai] aria_snapshot(mode='ai') ==="); s=pg.locator("body").aria_snapshot(mode="ai"); print(s)
    print("URL-like substrings (127.0.0.1|http:|about:) in ai snapshot:", any(x in s for x in ["127.0.0.1","http:","about:"]))
    cdp.send("Accessibility.enable")
    ax=cdp.send("Accessibility.getFullAXTree")["nodes"]
    keys=set()
    for n in ax: keys.update(n.keys())
    print("=== CDP AX node key union (top session):", sorted(keys))
    marks=[ (n.get("name",{}).get("value","")) for n in ax if isinstance(n.get("name"),dict) and "MARK" in n["name"].get("value","")]
    print("marker names visible in top-session AX tree:", marks)
    b.close()
print("=== E1-DESKTOP DONE ===")
# ---- E1b: per-frame CDP sessions (OOPIF/sandboxed), targets, per-frame AX markers ----
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto(f"http://127.0.0.1:{T}/", wait_until="load"); pg.wait_for_timeout(2000)
    top=pg.context.new_cdp_session(pg)
    try:
        tg=top.send("Target.getTargets")["targetInfos"]
        print("=== Target.getTargets (type/url/subtype) ===")
        for t in tg: print(f"  type={t.get('type')} subtype={t.get('subtype','')} url={t.get('url')}")
    except Exception as e: print("Target.getTargets ERROR", repr(e))
    print("=== per-frame CDP session: Page.getFrameTree root frame + AX markers ===")
    for f in pg.frames:
        try:
            s=pg.context.new_cdp_session(f)
            fr=s.send("Page.getFrameTree")["frameTree"]["frame"]
            s.send("Accessibility.enable")
            ax=s.send("Accessibility.getFullAXTree")["nodes"]
            marks=sorted({n["name"]["value"] for n in ax if isinstance(n.get("name"),dict) and "MARK" in n["name"].get("value","")})
            print(f"  frame={f.name!r} url={fr.get('url')} securityOrigin={fr.get('securityOrigin')!r} loaderId={(fr.get('loaderId') or '')[:8]} crossOriginIsolated={fr.get('crossOriginIsolatedContextType','')} AXmarkers={marks}")
            s.detach()
        except Exception as e: print(f"  frame={f.name!r} url={f.url} ERROR {repr(e)[:100]}")
    b.close()
print("=== E1b DONE ===")
