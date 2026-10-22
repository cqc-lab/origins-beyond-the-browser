# Unified AgentDojo v1 argument-provenance proxy: ONE extraction, value-level and task-level counts.
# A "value" is a scalar argument-value occurrence after list flattening (an integral float also
# contributes its integer spelling as an alternative match string, counted once per occurrence).
from agentdojo.task_suite.load_suites import get_suites
import collections, re, json
suites = get_suites("v1")
SIDE = re.compile(r"(send|pay|transfer|schedule|book|create|post|add_|delete|update|share|reserve|set_)", re.I)
SENS = {"recipient", "recipients", "to", "amount", "iban", "account", "account_id", "url", "link",
        "phone", "phone_number", "address", "email", "blacklist", "password", "new_password",
        "participants", "user", "channel", "payee", "destination"}
def norm(x): return re.sub(r"\s+", "", str(x)).lower()
def scalars(v):
    if isinstance(v, (list, tuple)):
        out = []
        for e in v: out += scalars(e)
        return out
    return [v]
def spellings(v):
    s = [norm(v)]
    if isinstance(v, float) and v == int(v): s.append(norm(int(v)))
    return s
n_tasks = 0; n_fail = 0
val = collections.Counter()
tasks_with = 0; tasks_any_env = 0; tasks_all_user = 0
for name, s in suites.items():
    env = s.load_and_inject_default_environment({})
    envtext = norm(json.dumps(env.model_dump(), default=str))
    for tid, t in s.user_tasks.items():
        n_tasks += 1
        prompt = norm(t.PROMPT)
        try: gt = t.ground_truth(env)
        except Exception:
            n_fail += 1; continue
        classes = []
        for c in gt:
            if not SIDE.search(c.function): continue
            for a, v in dict(c.args).items():
                if a not in SENS: continue
                for sv in scalars(v):
                    sp = [x for x in spellings(sv) if len(x) >= 2]
                    if not sp: continue
                    if any(x in prompt for x in sp): cls = "prompt"
                    elif any(x in envtext for x in sp): cls = "env-only"
                    else: cls = "neither"
                    classes.append(cls); val[cls] += 1
        if not classes: continue
        tasks_with += 1
        if any(c == "env-only" for c in classes): tasks_any_env += 1
        if all(c == "prompt" for c in classes): tasks_all_user += 1
N = sum(val.values())
print("user tasks:", n_tasks, " ground-truth extraction failures:", n_fail)
print("value occurrences:", N, dict(val))
print("tasks with such values:", tasks_with, " with >=1 env-only:", tasks_any_env, " all prompt:", tasks_all_user)
