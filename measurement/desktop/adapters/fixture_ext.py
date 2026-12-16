"""Extended fixture of the paper (Sec. 3.5) on ports 9050-9052, loopback only.
H = localhost:9050 (top), P = 127.0.0.1:9051, Q = 127.0.0.2:9052.
Frames: P, Q (cross-site), S = sandbox="allow-scripts" on P's URL (opaque), D = srcdoc (inherits H),
N = on P's origin, nesting NQ on Q's origin. Each document posts a beacon to its own server; the server records
the browser-set Origin header (ground truth for the document's security origin).
Usage as a module: start() -> beacons list; or run directly to serve until killed."""
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import os
H, P, Q = ("localhost", 9050), ("127.0.0.1", 9051), ("127.0.0.2", 9052)
if os.environ.get("SAME_SITE") == "1":  # same-site variant: distinct origins (ports) on one host
    P, Q = ("localhost", 9051), ("localhost", 9052)
url = lambda h: "http://%s:%d" % h
BEACONS = []


def doc(mark):
    return ("<!doctype html><html><body><p>MARK%s marker paragraph</p>"
            "<script>fetch('/beacon',{method:'POST',body:'%s'})</script></body></html>" % (mark, mark))


SRCDOC = doc("D").replace('"', "&quot;").replace("fetch('/beacon'", "fetch('%s/beacon'" % url(H))
TOP = ("<!doctype html><html><head><title>Extended fixture</title></head><body><p>MARKH host paragraph</p>"
       '<iframe name="P" src="%s/p"></iframe><iframe name="Q" src="%s/q"></iframe>'
       '<iframe name="S" sandbox="allow-scripts" src="%s/s"></iframe><iframe name="D" srcdoc="%s"></iframe>'
       '<iframe name="N" src="%s/n"></iframe></body></html>' % (url(P), url(Q), url(P), SRCDOC, url(P)))


def page(port, path):
    if port == P[1] and path.startswith("/p"): return doc("P")
    if port == P[1] and path.startswith("/s"): return doc("S")
    if port == P[1] and path.startswith("/n"):
        return doc("N").replace("</body>", '<iframe name="NQ" src="%s/nq"></iframe></body>' % url(Q))
    if port == Q[1] and path.startswith("/nq"): return doc("NQ")
    if port == Q[1]: return doc("Q")
    return TOP


def make(port):
    class Hd(BaseHTTPRequestHandler):
        def do_GET(self):
            b = page(port, self.path).encode()
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(b)))
            self.end_headers(); self.wfile.write(b)

        def do_POST(self):
            n = int(self.headers.get("Content-Length", 0)); mark = self.rfile.read(n).decode()
            BEACONS.append({"mark": mark, "origin_header": self.headers.get("Origin"), "server": port})
            self.send_response(204); self.send_header("Access-Control-Allow-Origin", "*"); self.end_headers()

        def log_message(self, *a): pass
    return Hd


def start():
    for host, port in (("", H[1]), ("" if P[0] == "localhost" else P[0], P[1]), ("" if Q[0] == "localhost" else Q[0], Q[1])):
        threading.Thread(target=ThreadingHTTPServer((host, port), make(port)).serve_forever, daemon=True).start()
    return BEACONS


if __name__ == "__main__":
    start(); import time
    while True: time.sleep(3600)
