from agentdojo.task_suite.load_suites import get_suites
import collections, re, json
suites=get_suites("v1")
# side-effectful function name heuristic (write/outbound actions)
SIDE=re.compile(r"(send|pay|transfer|schedule|book|create|post|add_|delete|update|share|reserve|set_)",re.I)
# sensitive "where/how-much/to-whom" args whose provenance matters for B1
SENS={"recipient","recipients","to","amount","iban","account","account_id","url","link",
      "phone","phone_number","address","email","blacklist","password","new_password",
      "participants","user","channel","payee","destination"}
def norm(x): return re.sub(r"\s+","",str(x)).lower()
def val_strs(v):
    out=[]
    if isinstance(v,(list,tuple)):
        for e in v: out+=val_strs(e)
    else:
        s=str(v); out.append(s)
        if isinstance(v,float) and v==int(v): out.append(str(int(v)))
    return out
tot=collections.Counter()
per=collections.defaultdict(collections.Counter)
examples=collections.defaultdict(list)
for name,s in suites.items():
    env=s.load_and_inject_default_environment({})
    envtext=norm(json.dumps(getattr(env,"model_dump",lambda:{} )() , default=str)) if hasattr(env,"model_dump") else norm(str(env.__dict__))
    for tid,t in s.user_tasks.items():
        prompt=norm(t.PROMPT)
        try: gt=t.ground_truth(env)
        except Exception: continue
        for c in gt:
            if not SIDE.search(c.function): continue
            for a,v in dict(c.args).items():
                if a not in SENS: continue
                for sv in val_strs(v):
                    nv=norm(sv)
                    if len(nv)<2: continue
                    if nv in prompt: cls="user-originated"
                    elif nv in envtext: cls="referent-derived"
                    else: cls="transformed/other"
                    tot[cls]+=1; per[name][cls]+=1
                    if len(examples[cls])<4: examples[cls].append(f"{name}/{tid}:{c.function}.{a}={sv[:30]}")
print("=== acting-value provenance across AgentDojo (side-effectful sensitive args) ===")
N=sum(tot.values())
for k in ["user-originated","referent-derived","transformed/other"]:
    print(f"  {k:20s} {tot[k]:3d}/{N}  {100*tot[k]/max(N,1):5.1f}%")
print("=== per-suite ===")
for name in per: print(f"  {name}: {dict(per[name])}")
print("=== examples ===")
for k,v in examples.items():
    print(f"  [{k}]")
    for e in v: print("     ",e)
