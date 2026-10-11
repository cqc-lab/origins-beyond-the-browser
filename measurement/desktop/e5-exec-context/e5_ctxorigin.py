#!/usr/bin/env python3
# E5: (a) CDP Runtime.executionContextCreated -> ExecutionContextDescription.origin per frame (main world and
#     isolated world), joined to frames by auxData.frameId; (b) D4 main-world self.origin under a hostile
#     document that shadows the accessor (frame Q); (c) isolated-world self.origin (Page.createIsolatedWorld +
#     Runtime.evaluate with contextId). Same cross-site fixture as E4 (localhost / 127.0.0.1 / 127.0.0.2).
import sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright
CHROME=sys.argv[1]
T=("localhost",8930); P=("127.0.0.1",8931); Q=("127.0.0.2",8932)
def url(h): return f"http://{h[0]}:{h[1]}"
LIE=url(P)  # what the hostile document claims to be
SHADOW=(f'<script>Object.defineProperty(self,"origin",{{value:"{LIE}",configurable:true}});'
        f'Object.defineProperty(document,"URL",{{value:"{LIE}/",configurable:true}});</script>')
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
    if port==Q[1] and path.startswith("/?n="): return b'<!doctype html><body><p>MARKNQ nested cross-origin</p></body>'
    if port==Q[1]: return (SHADOW+'<p>MARKQ cross-origin widget content</p>').encode()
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
    pg=b.new_page()
    top=pg.context.new_cdp_session(pg); top.send("Page.enable")
    ctxs=[]  # (session-label, ExecutionContextDescription)
    top.on("Runtime.executionContextCreated", lambda e: ctxs.append(("page", e["context"])))
    top.send("Runtime.enable")
    pg.goto(url(T)+"/", wait_until="load"); pg.wait_for_timeout(2500)
    print("browser", b.version, "fixture sites:", url(T), url(P), url(Q))
    print("hostile Q shadows self.origin and document.URL to", LIE)
    # frameId -> name map, from the page-session tree and each OOPIF's own tree
    fid={}
    def walk(n):
        f=n["frame"]; fid[f["id"]]=f.get("name","") or "top"
        for c in n.get("childFrames",[]): walk(c)
    walk(top.send("Page.getFrameTree")["frameTree"])
    sessions={}
    for f in pg.frames:
        try:
            s=pg.context.new_cdp_session(f); s.send("Page.enable"); walk(s.send("Page.getFrameTree")["frameTree"])
            s.on("Runtime.executionContextCreated", lambda e, nm=f.name: ctxs.append((f"own:{nm}", e["context"])))
            s.send("Runtime.enable"); sessions[f.name]=(s, True)
        except Exception: sessions[f.name]=(top, False)
    pg.wait_for_timeout(1000)
    print("=== (a) Runtime.executionContextCreated: main-world (isDefault) contexts, joined by auxData.frameId ===")
    seen=set()
    for lbl,c in ctxs:
        aux=c.get("auxData",{});
        if not aux.get("isDefault"): continue
        key=(aux.get("frameId"), c.get("origin"))
        if key in seen: continue
        seen.add(key)
        print(f"  frame={fid.get(aux.get('frameId'),'?')!r:8} session={lbl:10} type={aux.get('type')} origin={c.get('origin')!r} name={c.get('name')!r}")
    print("=== (b)/(c) per frame: D4 main-world self.origin | isolated-world self.origin | isolated-world context origin ===")
    for f in pg.frames:
        s,own=sessions[f.name]
        try: main=f.evaluate("() => self.origin")
        except Exception as e: main=f"ERROR {e}"
        # frameId of this frame
        frame_id=None
        for k,v in fid.items():
            if v==(f.name or "top"): frame_id=k
        iso="-"; isoorg="-"
        try:
            r=s.send("Page.createIsolatedWorld", {"frameId": frame_id, "worldName": "e5probe", "grantUniveralAccess": False})
            cid=r["executionContextId"]
            iso=s.send("Runtime.evaluate", {"expression":"self.origin","contextId":cid,"returnByValue":True})["result"].get("value")
            for lbl,c in ctxs:
                if c.get("id")==cid and lbl==("own:"+f.name if own else "page"): isoorg=c.get("origin")
        except Exception as e: iso=f"ERROR {e}"
        print(f"  name={f.name or 'top'!r:8} url={f.url:42} | main-world self.origin={main!r} | isolated-world self.origin={iso!r} | isolated ctx origin={isoorg!r} | session={'own' if own else 'page'}")
    b.close()
print("=== E5 DONE ===")
