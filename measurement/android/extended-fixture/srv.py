#!/usr/bin/env python3
# E1-Android fixture server: serves a directory and logs POST Origin headers (ground truth per frame).
import sys, os, json, time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
port=int(sys.argv[1]); d=sys.argv[2]; logf=sys.argv[3]
class H(SimpleHTTPRequestHandler):
    def __init__(self,*a,**k): super().__init__(*a,directory=d,**k)
    def do_POST(self):
        n=int(self.headers.get("Content-Length","0")); body=self.rfile.read(n).decode(errors="replace")
        with open(logf,"a") as f: f.write(json.dumps({"t":time.time(),"server":port,"path":self.path,"Origin":self.headers.get("Origin"),"Referer":self.headers.get("Referer"),"body":body})+"\n")
        self.send_response(200); self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Content-Length","2"); self.end_headers(); self.wfile.write(b"ok")
    def do_OPTIONS(self):
        self.send_response(204); self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Access-Control-Allow-Headers","*"); self.end_headers()
    def end_headers(self):
        self.send_header("Cache-Control","no-store"); super().end_headers()
    def log_message(self,*a): pass
ThreadingHTTPServer(("127.0.0.1",port),H).serve_forever()
