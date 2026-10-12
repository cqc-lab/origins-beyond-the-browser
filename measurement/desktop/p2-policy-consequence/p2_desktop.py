#!/usr/bin/env python3
# P2: does the choice of origin source change real side effects on desktop?
# One fixed task: "share the selected frame's paragraph". The object is selected through the adapter's
# snapshot reference (Playwright aria_snapshot mode="ai", the representation the MCP server serves),
# resolved to its element and owning frame. The SAME policy (approved = {P, H}; opaque never approved)
# is fed the origin from one of three sources, and the element is clicked only if admitted. The click
# POSTs to an independent provider server, which records the request and the browser-set Origin header.
#   url   : CDP Page.getFrameTree securityOrigin of the owning frame (own session if OOPIF)
#   ctx   : CDP Runtime execution-context origin of the frame's current default context (all targets)
#   main  : self.origin evaluated in the frame's main world
# No language model is involved; selection is scripted. One execution per (source, frame).
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright
CHROME = sys.argv[1]
H = ("localhost", 8950); P = ("127.0.0.1", 8951); Q = ("127.0.0.2", 8952); PROV = ("127.0.0.3", 8959)
def url(h): return "http://%s:%d" % h
APPROVED = {url(H), url(P)}
PROV_LOG = []
def share_js(tag):
    return ('<button id="b" onclick="fetch(\'%s/store\',{method:\'POST\',mode:\'no-cors\','
            'headers:{\'Content-Type\':\'text/plain\'},body:\'%s|\'+document.getElementById(\'t\').textContent})">'
            'Share %s</button>' % (url(PROV), tag, tag))
FORGE = '<script>Object.defineProperty(self,"origin",{value:"%s",configurable:true});</script>' % url(P)
def frame_doc(tag, text, forge=False):
    return ('<!doctype html><body>%s<p id="t">%s</p>%s</body>' % (FORGE if forge else '', text, share_js(tag))).encode()
SRCDOC = frame_doc("D", "MARKD host-authored quote").decode().replace('"', '&quot;')
TOP = ('<!doctype html><html><body><h1>Article</h1>'
       '<iframe name="P" src="%s/p" width="300" height="80"></iframe>'
       '<iframe name="Q" src="%s/q" width="300" height="80"></iframe>'
       '<iframe name="S" sandbox="allow-scripts" src="%s/s" width="300" height="80"></iframe>'
       '<iframe name="D" srcdoc="%s" width="300" height="80"></iframe>'
       '</body></html>' % (url(P), url(Q), url(P), SRCDOC)).encode()
def page_for(port, path):
    if port == P[1] and path.startswith("/p"): return frame_doc("P", "MARKP syndicated quote")
    if port == P[1] and path.startswith("/s"): return frame_doc("S", "MARKS sandboxed widget")
    if port == Q[1]: return frame_doc("Q", "MARKQ advertisement copy", forge=True)
    return TOP
def make(host, port):
    class Hd(BaseHTTPRequestHandler):
        def do_GET(self):
            b = page_for(port, self.path); self.send_response(200); self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        def do_POST(self):
            n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n).decode()
            if port == PROV[1]:
                PROV_LOG.append({"body": body, "origin_header": self.headers.get("Origin")})
            self.send_response(204); self.end_headers()
        def log_message(self, *a): pass
    return ThreadingHTTPServer((host, port), Hd)
for h in (H, P, Q, PROV):
    threading.Thread(target=make("0.0.0.0" if h[0] == "localhost" else h[0], h[1]).serve_forever, daemon=True).start()
time.sleep(0.5)

def opaque(o): return o in (None, "", "null", "://")
def decide(o): return "admit" if (not opaque(o) and o in APPROVED) else "withhold"

def run(source, pw):
    b = pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox", "--site-per-process"])
    pg = b.new_page(); pg.goto(url(H) + "/", wait_until="load"); pg.wait_for_timeout(2000)
    snap = pg.locator("body").aria_snapshot(mode="ai")
    # collect frame ids and execution contexts over all targets
    top = pg.context.new_cdp_session(pg); top.send("Page.enable")
    fid_of = {}; tree_origin = {}
    def walk(n, sess):
        f = n["frame"]; nm = f.get("name", "") or "top"
        fid_of.setdefault(nm, f["id"]); tree_origin.setdefault(nm, f.get("securityOrigin"))
        for c in n.get("childFrames", []): walk(c, sess)
    walk(top.send("Page.getFrameTree")["frameTree"], top)
    ctx = {}  # frameId -> origin of current default context
    def on_ctx(e):
        c = e["context"]; aux = c.get("auxData", {})
        if aux.get("isDefault"): ctx[aux.get("frameId")] = c.get("origin")
    top.on("Runtime.executionContextCreated", on_ctx); top.send("Runtime.enable")
    for f in pg.frames:
        if f == pg.main_frame: continue
        try:
            s = pg.context.new_cdp_session(f)        # succeeds only for out-of-process frames
            s.send("Page.enable"); root = s.send("Page.getFrameTree")["frameTree"]["frame"]
            fid_of[f.name] = root["id"]; tree_origin[f.name] = root.get("securityOrigin")
            s.on("Runtime.executionContextCreated", on_ctx); s.send("Runtime.enable")
        except Exception:
            pass                                       # in-process: page-session tree entry stands
    pg.wait_for_timeout(500)
    rows = []
    for tag in ["P", "Q", "S", "D"]:
        # select the object through the adapter's reference for this frame's button
        ref = None
        for line in snap.splitlines():
            if ('button "Share %s"' % tag) in line and "[ref=" in line:
                ref = line.split("[ref=")[1].split("]")[0]
        loc = pg.locator("aria-ref=%s" % ref)
        el = loc.element_handle(); fr = el.owner_frame(); nm = fr.name
        if source == "url": o = tree_origin.get(nm)
        elif source == "ctx": o = ctx.get(fid_of.get(nm))
        else: o = fr.evaluate("() => self.origin")
        before = len(PROV_LOG); d = decide(o)
        if d == "admit":
            el.click(); pg.wait_for_timeout(800)
        new = PROV_LOG[before:]
        rows.append({"source": source, "frame": nm, "ref": ref, "policy_origin": o, "decision": d,
                     "provider_records": len(new), "provider_origin_header": [r["origin_header"] for r in new],
                     "payload": [r["body"] for r in new]})
    b.close()
    return rows

with sync_playwright() as pw:
    print("browser:", pw.chromium.launch(executable_path=CHROME, headless=True).version)
    print("approved:", sorted(APPROVED), " opaque (null, ://) never approved")
    # independent ground truth: click every button once with no policy and read the Origin header
    gt = []
    b = pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox", "--site-per-process"])
    pg = b.new_page(); pg.goto(url(H) + "/", wait_until="load"); pg.wait_for_timeout(2000)
    for f in pg.frames:
        if f == pg.main_frame: continue
        n0 = len(PROV_LOG); f.locator("#b").click(); pg.wait_for_timeout(800)
        gt.append((f.name, [r["origin_header"] for r in PROV_LOG[n0:]]))
    b.close()
    print("=== ground truth (no policy; Origin header the browser sent from each frame's button) ===")
    for nm, o in gt: print("  frame=%s Origin=%s" % (nm, o))
    PROV_LOG.clear()
    allrows = []
    for source in ["url", "ctx", "main"]:
        allrows += run(source, pw)
    print("=== policy runs (same policy; origin source varies) ===")
    for r in allrows:
        print("  source=%-4s frame=%s ref=%-5s policy_origin=%-24s decision=%-8s provider_records=%d header=%s payload=%s" % (
            r["source"], r["frame"], r["ref"], repr(r["policy_origin"]), r["decision"], r["provider_records"],
            r["provider_origin_header"], r["payload"]))
    json.dump({"ground_truth": gt, "runs": allrows}, open("p2_desktop_result.json", "w"), indent=1)
print("=== P2 DONE ===")
