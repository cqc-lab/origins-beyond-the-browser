# Artifact: "Origins Beyond the Browser: Measuring and Binding Web Document Origin at LLM-Agent Execution Boundaries"

Anonymized artifact for review. It contains the fixtures, probe scripts, collectors, patches, harness scripts, and per-condition logs behind every table and number in the submission, organized as an evidence map. All results are functional checks with one logged execution per condition; nothing here is a success rate or a prevalence estimate. Read `NOTES_ON_LOGS.md` before interpreting individual logs. `MANIFEST.txt` lists every file with its SHA-256.

## 1. Environments (paper Table 1)

| Paper row | Software (exact) |
|---|---|
| A1, A2 (research image) | Modified AOSP, emulator image `CP2A.260605.016` (Android 17 / SDK 37); WebView provider `com.android.webview` 145.0.7632.218; host = AOSP WebView shell; collectors: public-API `AccessibilityService` (A1) and framework node-delivery callback (A2) with every other research modification disabled |
| A3 (stock) | Stock `google_apis` Android 16 image (`sdk_gphone64_x86_64`, build `BE2A.250530.026.F3`); stock `com.google.android.webview` 133.0.6943.137; System WebView Shell; the public-API collector is the only non-stock component |
| D1–D5 (desktop) | Stock Chromium 153.0.8010.12 (Playwright browser build 1243, `--site-per-process`); Playwright-Python 1.63.0 (D1 default/"ai", D2–D5); Node Playwright 1.64.0-alpha (MCP run); `@playwright/mcp` 0.0.83; Node 22.16.0 |
| Gate | Chromium `content_shell` 157.0.8086.0 built from chromium `a1cdd79d10f66d7c07eec1ebf696c2bcb184fd89` with the patches in `gate/patches/`; modified AOSP as above; experimental in-memory message provider |

Blink source cited for the URL-derived `Page.Frame.securityOrigin`: `third_party/blink/renderer/core/inspector/inspector_page_agent.cc`, `InspectorPageAgent::BuildObjectForFrame`, at the revision above (`loader->Url()` → `SecurityOrigin::Create(url)` → `setSecurityOrigin(security_origin->ToRawString())`).

## 2. Layout

```
measurement/
  desktop/
    e0-snapshots/        aria snapshot default vs "ai" vs MCP browser_snapshot (Table 3 D1 rows)
    e1-nontuple/         sandboxed / srcdoc / nested frames: ground truth, location.origin, frame tree (Table 2, Table 3 D2–D3)
    e4-crosssite/        genuinely cross-site fixture: page-session vs all-targets join, D4 main world (§3.4, Table 3)
    e5-exec-context/     execution-context origin (D5), isolated-world evaluate, main-world forgery by Q (§3.5, Table 2)
    p2-policy-consequence/ one policy, three origin sources, real writes to a provider server (§4, Table 4)
    mcp-join-click/      real @playwright/mcp run: reference → frame → frame tree join, share clicks, stale refs (§3.3, §6.3)
  android/
    extended-fixture/    same seven-frame fixture on WebView 145 (research image) and stock WebView 133 (`stock/`) (§3.2, §3.5, Table 9 in Appendix D)
    base-fixture/        two-frame fixture, framework callback + standalone collector, full extras (§3.2 counts 191/164/93/11)
gate/
  final-build/           the six §6 experiments re-run on ONE build (logs/, harness/), plus the first attempt that exposed a finalization bug
  src/                   full research patches with base revisions: AOSP frameworks/base diff + new files (reference table, broker, authentication), Chromium diff
  patches/               the two deltas (authenticated delivery, committed-origin stamp) as originally applied
  impersonator/          zero-permission impersonating application (manifest, activity)
  harness/               shell harnesses for each gate experiment
  logs/                  earlier per-experiment logs (kept for history; superseded by final-build/logs)
  offline-policy/        S1 policy-unit replay (Appendix A, Table 8)
workload-proxy/          AgentDojo argument-provenance classification (§4)
live-pilot/              7B planner pilot cited only in Limitations (0/24)
cost/                    component timing samples cited in §5
```

## 3. Evidence map (paper item → files → what to look for)

| Paper item | Files | Expected content |
|---|---|---|
| §3.1 ground truth (`self.origin` = `Origin` header; S `null`, D inherited) | `measurement/desktop/e1-nontuple/e1d_originhdr.txt`, `e1c_frames.txt`; Android: `measurement/android/extended-fixture/origin_log.jsonl`, `stock/origin_log.jsonl` | per-frame `self.origin`, `location.origin`, and server-logged `Origin` header |
| §3.2 Android extras, 0 origin keys, address-bar-only URL; Table 9 (Appendix D) counts 68 / 76 / 42 / 14·12·14 / 2 | `measurement/android/extended-fixture/a11ydump_full_aosp.log` (68 records), `stock/a11ydump_full.log` (76), `stock/out.txt` | `pkg=…webview_shell cls=…TextView`, extras `unclipped*`, `hint`, `cssDisplay`, `chromeRole`, (`roleDescription` on stock); no key containing origin/securityorigin/weborigin/srcref/documenturl; `http://` only in `url_field` |
| §3.2 base-fixture counts 191 / 164 / 93 / 11 | `measurement/android/base-fixture/full_extras.log`, `standalone_dump.log`, `extras_finding.txt`, collectors `*.java` | 191 delivery records, 164 for the shell package, 93 with `chromeRole`, 11 URL values (all address bar) |
| §3.3 snapshots: default = main frame only; "ai" = MCP body; refs `f1e2`/`f2e2`; no origin | `measurement/desktop/e0-snapshots/e0_py_1243.txt`, `e0_mcp_1243.txt` | both snapshot bodies; MCP output adds a `### Page` header with the page URL |
| §3.3 CDP AX key union; page-session tree holds only top nodes | `measurement/desktop/e1-nontuple/e1_desktop_1243.txt` (see `NOTES_ON_LOGS.md` item 1), `e1_desktop_1243_b.txt` | key union listing; `HOSTMARK` only |
| §3.3 MCP join recovers distinct origins; both share clicks executed with no policy; research-only P-only check | `measurement/desktop/mcp-join-click/result.json`, `run.log`, `probe.cjs`, `tools.json`, `package-lock.json`, `source-audit.txt` | `aria-ref` → element → owning frame → frame CDP session → `Page.getFrameTree`; server records for P and Q clicks |
| §3.4 cross-site: page session lists top + srcdoc only; five iframe targets; all-targets join recovers tuple origins | `measurement/desktop/e4-crosssite/e4_crosssite.txt`, `e4_crosssite.py` | `Target.getTargets` with 5 `iframe` targets; per-frame `securityOrigin` from own sessions |
| §3.5 / Table 2: S `location.origin` = P (URL), frame tree = P (URL); D `location.origin` = `null`, frame tree `://` | `measurement/desktop/e1-nontuple/e1c_frames.txt`, `e1d_originhdr.txt`, `e4-crosssite/e4_crosssite.txt` | columns per frame |
| §3.5 / Table 2 / Table 3 D5: execution-context `origin` = tuple / inherited / `://` for S | `measurement/desktop/e5-exec-context/e5_ctxorigin.txt`, `e5_ctxorigin.py` | section (a): `Runtime.executionContextCreated` joined by `auxData.frameId` |
| §3.5 / Table 3 D4: main-world `self.origin` forged by Q; isolated world correct | `measurement/desktop/e5-exec-context/e5_ctxorigin.txt` | section (b)/(c): Q main-world `http://127.0.0.1:8931` (forged) vs isolated-world `http://127.0.0.2:8932` |
| §4 / Table 4: one policy (approved {H, P}, opaque never approved) fed the frame-tree, main-world, or execution-context origin; writes reach a provider server | `measurement/desktop/p2-policy-consequence/p2_desktop.py`, `p2_desktop.txt`, `p2_desktop_result.json` | ground truth (Origin header per button): P tuple, Q tuple, S `null`, D host; frame tree: S stored with `Origin: null`, D withheld; main world: Q stored; execution context: P and D stored only |
| §4 three policies: origin check off = package-only (admits both); blanket rejection withholds both by definition; origin-aware admits P only | `gate/logs/onoff_out.txt`; `gate/logs/binding_lifetime_b1b2_out.txt` (B1 row 1: identical digest, two refs, two origins) | only the origin toggle is executed; the other two policies are definitional, not separately run |
| Appendix C AgentDojo proxy (summarised in §4): 42 of 78 scalar argument values environment-only; 22 of 43 tasks (of 97) | `workload-proxy/b1-frontier/measure_unified.py` and `measure_unified_out_2026-10-12.txt` (one extraction, one field set, value- and task-level counts). Earlier scripts `measure_b1.py` / `measure_b1b.py` used two different field sets and counted an integral float under two spellings; they are kept for transparency, not cited | `value occurrences: 78 {'prompt': 31, 'env-only': 42, 'neither': 5}`; `tasks with such values: 43  with >=1 env-only: 22` |
| §5 stamp fields and OS record (`obj`, `doc`, `org`, `dig`, `src=pkg\|uid\|cert\|auth`) | `gate/patches/e3_contentshell_patch.diff` (stamp), `e2_patch.diff` (OS record + decision), `e2_patch.py`, `e2_patch2.py`, `e3_patch.py` | `PcafSecurityOriginForTree` (`RenderFrameHostImpl::FromAXTreeID` → `GetLastCommittedOrigin().Serialize()`); ledger `REF_SRC`/`OBJ_SRC`, `isTrustedBrowser`, `refAuthenticated`, `unauthenticated-stamp` |
| §5 cost sentence (tens to low hundreds of µs, components only) | `cost/pcaf_latency.txt` | mint/verify microsecond samples; no end-to-end figure |
| §6.1 origin check off/on: P stored both; Q stored off, withheld `origin-policy` on | `gate/final-build/logs/onoff_out.txt` | four decision lines with `new_commits` |
| §6.2 binding: admit; `object-mismatch`; `bind-mismatch` (claimed origin P for Q's record); `origin-policy` | `gate/final-build/logs/b1b2_out.txt` (B1), harness `gate/final-build/harness/f_b1b2.sh` | B1 rows |
| §6.2 Table 5 non-tuple through the gate (S `null`, D host-inherited; {P} vs {P,H}) | `gate/final-build/logs/nontuple_out.txt`, harness `gate/final-build/harness/f_nontuple.sh` | `mint [MARKS] … org=null`, `mint [MARKD] … org=http://127.0.0.1:8900`; decisions under both approved sets |
| §6.3 Table 6 lifetime (immutable admit after navigation; live `stale-navigated`) | `gate/final-build/logs/b1b2_out.txt` (B2) | `decision=stale-navigated` for live after P→P′ and P→Q |
| §6.3 preparation/finalization pair | `gate/final-build/logs/finalize_out.txt`, harness `gate/final-build/harness/f_finalize.sh` | control: minted, admitted, 1 stored; race: 0 references minted, later call `unknown-ref` |
| §6.3 in-place change: snapshot transmitted; live re-check did not detect the mutation (one mutated, one unmutated case) | `gate/final-build/logs/inplace_out.txt` | approved digests vs transmitted digests; the live reference is admitted in the mutated case (no re-check diagnostics are logged) |
| §6.3 desktop: in-place leaves origin, `frameId`, `loaderId` unchanged; stale ref rejected before refresh, string reused after | `measurement/desktop/mcp-join-click/result.json`, `run.log` | `Ref … not found` before refresh; same ref string after |
| §6.4 Table 7 authenticated delivery (genuine browser with certificate pinned admit; impersonator `unauthenticated-stamp`; check off admit; wrong pin withheld) | `gate/final-build/logs/auth_out.txt`, harness `gate/final-build/harness/f_auth.sh`, app `gate/impersonator/` | `src=com.example.impersonator\|<uid>\|<cert>\|…` vs `src=org.chromium.content_shell_apk\|…`; `new_commits=0` for withheld rows |
| §6.2 "re-selecting P costs one extra broker request" (removed from v2 body; kept for completeness) | `gate/logs/recovery_cprime_out.txt` | direct-Q gate on/off and recovery rows |
| Limitations: pilot 0 of 24 | `live-pilot/f2_out.txt`, `f2.sh`, `parse.py`; 8/8 pilot in `gate/logs/recovery_cprime_out.txt` | per-style `Q-selected=0/6` |
| Appendix A / Table 8 offline policy function | `gate/offline-policy/S1.java`, `S1_out.txt` | matrix with only the non-approved-origin row differing (`ADMIT` vs `ORIGIN_POLICY`) |
| Appendix B desktop probe details (identifier scope, forgery test) | `measurement/desktop/mcp-join-click/result.json` (`resolved[*].ax.nodes`: nodeId/backendDOMNodeId collide across P and Q), `initial-completed.json`; `e5-exec-context/` | — |

## 4. How to re-run what can be re-run without the research image

- Desktop probes (`e0_py.py`, `e1_desktop.py`, `e1c_frames.py`, `e1d_originhdr.py`, `e4_crosssite.py`, `e5_ctxorigin.py`): `python3 <script> <path-to-chromium-153-binary>`; each starts its own loopback servers (ports 89xx) and prints the same sections as the stored `.txt`. Playwright-Python 1.63.0 with browser build 1243. `e0_mcp.cjs` and `mcp-join-click/probe.cjs` need Node and the pinned `package-lock.json`.
- Stock Android collector (A3): install the public-API accessibility service from the base-fixture collector source (`standalone_WebOriginDumpService.java`), serve `extended-fixture/{host,a,b}` with `srv.py` on ports 8900–8902, `adb reverse` them, and run `f3e1.sh` on a stock `google_apis` Android 16 AVD with System WebView Shell. Expected: the counts in Table 9, column "Ext. A3".
- AgentDojo proxy: in an environment with `agentdojo` v1 installed, `python measure_b1.py` and `python measure_b1b.py` (re-run outputs are included).
- Offline policy function: `javac S1.java && java S1`.
- Gate experiments require the modified AOSP image and the patched `content_shell`: apply `gate/src/aosp/frameworks_base_tracked.diff` and copy `gate/src/aosp/new_files/` onto frameworks/base at the revision in `gate/src/REVISIONS.txt`, apply `gate/src/chromium/chromium_tracked.diff` to Chromium a1cdd79d, then run `gate/final-build/harness/run_all.sh`. The agent test harness and the in-memory provider app are not included (separate project); their decisions appear in the logs, and the harness scripts show every property and command used. Logs are included for every condition in the paper.

## 5. What is not claimed

No defense rate, no exploit of a shipping agent, no same-origin-policy bypass, no vulnerability in Chromium or Android. The default behaviours measured here (snapshots without origins, URL-derived DevTools frame origins) are properties of interfaces that were not specified to carry origins. Live-pilot logs do not exercise the threat or the gate. Native-application (non-web) results from a companion prototype are not part of this artifact and are never pooled with these results.
