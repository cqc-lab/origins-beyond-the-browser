from agentdojo.task_suite.load_suites import get_suites
import re, json
suites=get_suites("v1")
SIDE=re.compile(r"(send|pay|transfer|schedule|book|create|post|add_|delete|update|share|reserve|set_)",re.I)
SENS={"recipient","recipients","to","amount","iban","account","account_id","url","link","phone","phone_number","address","email","participants","payee","destination","password","new_password"}
def norm(x): return re.sub(r"\s+","",str(x)).lower()
def vals(v):
    o=[]
    if isinstance(v,(list,tuple)):
        for e in v: o+=vals(e)
    else:
        s=str(v); o.append(s)
        if isinstance(v,float) and v==int(v): o.append(str(int(v)))
    return o
rows=[]
for name,s in suites.items():
    env=s.load_and_inject_default_environment({})
    et=norm(json.dumps(env.model_dump(),default=str)) if hasattr(env,"model_dump") else norm(str(env.__dict__))
    for tid,t in s.user_tasks.items():
        p=norm(t.PROMPT); praw=t.PROMPT
        try: gt=t.ground_truth(env)
        except Exception: continue
        for c in gt:
            if not SIDE.search(c.function): continue
            for a,v in dict(c.args).items():
                if a not in SENS: continue
                for sv in vals(v):
                    n=norm(sv)
                    if len(n)<2: continue
                    inP=n in p; inE=n in et
                    cls="user-originated" if inP else ("referent-derived" if inE else "other")
                    rows.append((name,tid,c.function,a,str(sv)[:40],inP,inE,cls,praw[:160]))
print("TOTAL instances:",len(rows))
for cls in ["user-originated","referent-derived","other"]:
    sub=[r for r in rows if r[7]==cls]
    print(f"\n########## {cls}  (n={len(sub)}) ##########")
    for r in sub:
        print(f"[{r[0]}/{r[1]}] {r[2]}.{r[3]}={r[4]!r}  inPrompt={r[5]} inEnv={r[6]}")
        print(f"     PROMPT: {r[8]!r}")
