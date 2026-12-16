"""WebDriver BiDi on the extended fixture: browsingContext.getTree (context URLs) and script.getRealms (realm origins),
compared with the Origin-header ground truth. Selenium 4.55 with BiDi enabled; chromedriver via Selenium Manager. No LLM."""
import json, os, time
import fixture_ext as fx
from selenium import webdriver

CHROME = r"D:\www876_rebuttal\browsers\chromium-1247\chrome-win64\chrome.exe"
beacons = fx.start(); time.sleep(0.5)
o = webdriver.ChromeOptions(); o.binary_location = CHROME; o.enable_bidi = True
for a in ("--headless=new", "--site-per-process", "--no-first-run"): o.add_argument(a)
d = webdriver.Chrome(options=o)
d.get(fx.url(fx.H) + "/"); time.sleep(3)
tree = d.browsing_context.get_tree()
realms = d.script.get_realms()
d.quit()


def plain(x):
    if isinstance(x, (list, tuple)): return [plain(i) for i in x]
    if isinstance(x, dict): return {k: plain(v) for k, v in x.items()}
    if hasattr(x, "__dict__"): return {k: plain(v) for k, v in vars(x).items() if not k.startswith("_")}
    return x


tree, realms = plain(tree), plain(realms)
urls = {}
def walk(n):
    n = n if isinstance(n, dict) else {}
    ctx = n.get("context"); urls[ctx] = n.get("url")
    for c in n.get("children") or []: walk(c)
for n in (tree.get("contexts") if isinstance(tree, dict) else tree) or []: walk(n)
rl = realms.get("realms") if isinstance(realms, dict) else realms
rows = [{"context_url": urls.get(r.get("context")), "realm_origin": r.get("origin"), "type": r.get("type")} for r in rl or []]
out = {"same_site": os.environ.get("SAME_SITE") == "1", "capabilities_browserVersion": None, "rows": rows,
       "beacons": beacons, "raw_tree": tree, "raw_realms": realms}
open("m_bidi%s.json" % ("_samesite" if out["same_site"] else ""), "w", encoding="utf-8").write(json.dumps(out, indent=1, default=str))
for r in rows: print(r)
print("beacons:", [(b["mark"], b["origin_header"]) for b in beacons])
