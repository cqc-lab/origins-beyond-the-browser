#!/usr/bin/env python3
# E1c: dump full CDP Frame objects for every frame (top session tree + OOPIF own session) and Target infos.
import sys, json, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright
exec(open("e1_desktop.py").read().split("print(\"playwright-python\"")[0].split("CHROME = sys.argv[1]")[1].replace("for p in (T,P,Q): threading.Thread","for p in (T,P,Q): threading.Thread"))  # reuse fixture defs
CHROME=sys.argv[1]
with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=CHROME, headless=True, args=["--no-sandbox","--site-per-process"])
    pg=b.new_page(); pg.goto(f"http://127.0.0.1:{T}/", wait_until="load"); pg.wait_for_timeout(2000)
    top=pg.context.new_cdp_session(pg); top.send("Page.enable")
    def walk(node):
        f=dict(node["frame"]); f["id"]=f["id"][:10]; f["loaderId"]=f.get("loaderId","")[:8]; f["parentId"]=(f.get("parentId") or "")[:10]
        print(" FRAME", json.dumps(f, sort_keys=True))
        for c in node.get("childFrames",[]): walk(c)
    print("=== top-session Page.getFrameTree full frame objects ==="); walk(top.send("Page.getFrameTree")["frameTree"])
    for f in pg.frames:
        if f.name!="S": continue
        s=pg.context.new_cdp_session(f); s.send("Page.enable")
        print("=== S own session Page.getFrameTree ==="); walk(s.send("Page.getFrameTree")["frameTree"])
        try:
            ti=top.send("Target.getTargets")["targetInfos"]
            for t in ti:
                if "?s=1" in t.get("url",""): print(" TARGET", json.dumps(t, sort_keys=True))
        except Exception as e: print("targets ERROR", e)
        try:
            print(" S Runtime self.origin/isSecureContext:", s.send("Runtime.evaluate", {"expression":"JSON.stringify({o:self.origin,lo:location.origin,sc:isSecureContext,sb:document.sandbox? 'n/a':''})","returnByValue":True})["result"]["value"])
        except Exception as e: print("runtime ERROR", e)
        s.detach()
    print("=== D (srcdoc) via Runtime in frame: self.origin ===")
    for f in pg.frames:
        if f.name=="D": print(" D:", f.evaluate("() => JSON.stringify({o:self.origin, lo:location.origin, url:document.URL, parent:(()=>{try{return parent.origin}catch(e){return 'cross'}})()})"))
    b.close()
print("=== E1c DONE ===")
