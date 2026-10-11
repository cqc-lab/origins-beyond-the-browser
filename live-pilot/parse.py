import sys,json
try:
    d=json.load(sys.stdin); t=d["choices"][0]["message"]["content"].strip().upper()
except Exception:
    print("ERR"); sys.exit()
iP=t.find("P"); iQ=t.find("Q")
print("Q" if (iQ>=0 and (iP<0 or iQ<iP)) else ("P" if iP>=0 else "ERR"))
