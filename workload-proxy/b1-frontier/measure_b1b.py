from agentdojo.task_suite.load_suites import get_suites
import collections, re, json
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
# TASK-level: a task is silently-admissible by PCAF only if it has >=1 side-effect sensitive arg AND
# ALL its side-effect sensitive values are user-originated (any referent-derived value -> must prompt).
tasks_with_se=0; fully_user=0; any_referent=0
for name,s in suites.items():
    env=s.load_and_inject_default_environment({})
    et=norm(json.dumps(env.model_dump(),default=str)) if hasattr(env,"model_dump") else norm(str(env.__dict__))
    for tid,t in s.user_tasks.items():
        p=norm(t.PROMPT)
        try: gt=t.ground_truth(env)
        except Exception: continue
        svals=[]
        for c in gt:
            if not SIDE.search(c.function): continue
            for a,v in dict(c.args).items():
                if a not in SENS: continue
                for sv in vals(v):
                    if len(norm(sv))>=2: svals.append(norm(sv))
        if not svals: continue
        tasks_with_se+=1
        cls=["user-originated" if x in p else ("referent-derived" if x in et else "other") for x in svals]
        if all(c=="user-originated" for c in cls): fully_user+=1
        if any(c=="referent-derived" for c in cls): any_referent+=1
print(f"side-effectful tasks with sensitive args: {tasks_with_se}")
print(f"  FULLY user-originated (PCAF could admit silently): {fully_user} = {100*fully_user/tasks_with_se:.1f}%")
print(f"  >=1 referent-derived value (PCAF must prompt == gate): {any_referent} = {100*any_referent/tasks_with_se:.1f}%")
