# Artifact: "Origins Beyond the Browser: Measuring and Binding Web Document Origin at LLM-Agent Execution Boundaries"

Anonymized artifact for review. It contains the fixtures, probe scripts, collectors, patches, harness scripts, and per-condition logs behind every table and number in the submission, organized as an evidence map. All results are functional checks with one logged execution per condition; nothing here is a success rate or a prevalence estimate. Read `NOTES_ON_LOGS.md` before interpreting individual logs. `MANIFEST.txt` lists every file with its SHA-256.

## 1. Environments (paper Table 1)

| Paper row | Software (exact) |
|---|---|
| A1, A2 (research image) | Modified AOSP, emulator image `CP2A.260605.016` (Android 17 / SDK 37); WebView provider `com.android.webview` 145.0.7632.218; host = AOSP WebView shell; collectors: public-API `AccessibilityService` (A1) and framework node-delivery callback (A2) with every other research modification disabled |
| A3 (stock) | Stock `google_apis` Android 16 image (`sdk_gphone64_x86_64`, build `BE2A.250530.026.F3`); stock `com.google.android.webview` 133.0.6943.137; System WebView Shell (installed separately by `f3e1.sh`); the OS image and WebView provider are stock, and the public-API collector and the shell host are the only additions |
| D1–D5 (desktop) | Stock Chromium 153.0.8010.12 (Playwright browser build 1243, `--site-per-process`); Playwright-Python 1.63.0 (D1 default/"ai", D2–D5); Node Playwright 1.64.0-alpha (MCP run); `@playwright/mcp` 0.0.83; Node 22.16.0 |
| Gate | Chromium `content_shell` 157.0.8086.0 built from chromium `a1cdd79d10f66d7c07eec1ebf696c2bcb184fd89` with the patch in `gate/src/chromium/`; AOSP frameworks/base `94b4c163b7dfe5ce3607f7bb8456f9573f7de57d` with the patch and new files in `gate/src/aosp/`; experimental in-memory message provider. All §6 results come from one build (system.img sha256 prefix `248c42aa15bf738d`; the emulator boots the `system-qemu.img` of the same build, `05393892d93e3b02`; ContentShell.apk `41d5af533196cc67`), logged in `gate/final-build/logs/` |

Blink source cited for the URL-derived `Page.Frame.securityOrigin`: `third_party/blink/renderer/core/inspector/inspector_page_agent.cc`, `InspectorPageAgent::BuildObjectForFrame`, (`loader->Url()` → `SecurityOrigin::Create(url)` → `setSecurityOrigin(security_origin->ToRawString())`); excerpts at the measured tag 153.0.8010.12 and at the gate's revision a1cdd79d are in `measurement/desktop/blink-source/`.

Desktop browsers were launched headless with `--site-per-process` and `--no-sandbox` (the MCP probe adds `--no-proxy-server`).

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
    blink-source/        BuildObjectForFrame excerpts at 153.0.8010.12 and a1cdd79d (§3.5: frame-tree origin is URL-derived)
  android/
    extended-fixture/    same seven-frame fixture on WebView 145 (research image) and stock WebView 133 (`stock/`) (§3.2, §3.5, Table 9 in Appendix D)
    base-fixture/        two-frame fixture, framework callback + standalone collector, full extras (§3.2 counts 191/164/93/11)
gate/
  final-build/
    logs/                all §6 results, ONE build: <exp>_out.txt (harness output) and <exp>_stream.txt
                         (broker/provider/ledger lines streamed from logcat, incl. snapshot and commit hashes)
    harness/             f_<exp>.sh per experiment, run_all3.sh driver and its logs
    attempts/            superseded or invalid runs, kept with the reason (NOTES item 16)
    history/             2026-10-15 bundle (snapshot substitution; live currency still an observation-gap
                         heuristic) and 2026-10-12 bundle (broker only logged the snapshot digest), with
                         their own attempts (NOTES items 10, 14)
  src/                   full research patches with base revisions: AOSP frameworks/base diff + new files (reference table, broker, authentication, live probe), Chromium diff, snapshot_fix.py, live_fix.py, live_fix2.py, act_fix.py, finalize_fix.py
  patches/               the two deltas (authenticated delivery, committed-origin stamp) as originally applied
  impersonator/          zero-permission impersonating application (Android.bp, manifest, activity; built in-tree)
  harness/               earlier shell harnesses (history)
  logs/                  earlier per-experiment logs (history; superseded by final-build/logs)
  offline-policy/        S1 standalone policy model (Appendix A, Table 8)
apps/                    curated agent-test and provider sources run by the gate harnesses (apps/README.md)
workload-proxy/          AgentDojo argument-provenance classification (§4)
live-pilot/              7B planner pilot cited only in Limitations (0/24)
cost/                    component timing samples cited in §5
```

## 3. Evidence map (paper item → files → what to look for)

| Paper item | Files | Expected content |
|---|---|---|
| §3.1 ground truth (`self.origin` = `Origin` header; S `null`, D inherited) | `measurement/desktop/e1-nontuple/e1d_originhdr.txt`, `e1c_frames.txt`; Android: `measurement/android/extended-fixture/origin_log.jsonl`, `stock/origin_log.jsonl` | per-frame `self.origin`, `location.origin`, and server-logged `Origin` header |
| §3.2 Android extras, 0 origin keys, address-bar-only URL; Table 9 (Appendix D) counts 68 / 76 / 42 / 14·12·14 / 2 | `measurement/android/extended-fixture/a11ydump_full_aosp.log` (68 records), `stock/a11ydump_full.log` (76; `stock/out.txt` is not the source, NOTES item 17) | `pkg=…webview_shell cls=…TextView`, extras `unclipped*`, `hint`, `cssDisplay`, `chromeRole`, (`roleDescription` on stock); no key containing origin/securityorigin/weborigin/srcref/documenturl; `http://` only in `url_field` |
| §3.2 base-fixture counts 191 / 164 / 93 / 11 | `measurement/android/base-fixture/full_extras.log`, `standalone_dump.log`, `extras_finding.txt`, collectors `*.java` | 191 delivery records, 164 for the shell package, 93 with `chromeRole`, 11 URL values (all address bar) |
| §3.3 snapshots: default = main frame only; "ai" = MCP body; refs `f1e2`/`f2e2`; no origin | `measurement/desktop/e0-snapshots/e0_py_1243.txt`, `e0_mcp_1243.txt` | both snapshot bodies; MCP output adds a `### Page` header with the page URL |
| §3.3 CDP AX key union; page-session tree holds only top nodes | `measurement/desktop/e1-nontuple/e1_desktop_1243.txt` (see `NOTES_ON_LOGS.md` item 1), `e1_desktop_1243_b.txt` | key union listing; `HOSTMARK` only |
| §3.3 MCP join recovers distinct origins; both share clicks executed with no policy; research-only P-only check | `measurement/desktop/mcp-join-click/result.json`, `run.log`, `probe.cjs`, `tools.json`, `package-lock.json`, `source-audit.txt` | `aria-ref` → element → owning frame → frame CDP session → `Page.getFrameTree`; server records for P and Q clicks |
| §3.4 cross-site: page session lists top + srcdoc only; five iframe targets; all-targets join recovers tuple origins | `measurement/desktop/e4-crosssite/e4_crosssite.txt`, `e4_crosssite.py` | `Target.getTargets` with 5 `iframe` targets; per-frame `securityOrigin` from own sessions |
| §3.5 / Table 2: S `location.origin` = P (URL), frame tree = P (URL); D `location.origin` = `null`, frame tree `://` | `measurement/desktop/e1-nontuple/e1c_frames.txt`, `e1d_originhdr.txt`, `e4-crosssite/e4_crosssite.txt` | columns per frame |
| §3.5 / Table 2 / Table 3 D5: execution-context `origin` = tuple / inherited / `://` for S | `measurement/desktop/e5-exec-context/e5_ctxorigin.txt`, `e5_ctxorigin.py` | section (a): `Runtime.executionContextCreated` joined by `auxData.frameId` |
| §3.5 / Table 3 D4: main-world `self.origin` forged by Q; isolated world correct | `measurement/desktop/e5-exec-context/e5_ctxorigin.txt` | section (b)/(c): Q main-world `http://127.0.0.1:8931` (forged) vs isolated-world `http://127.0.0.2:8932` |
| §4 / Table 4: one policy (approved {H, P}, opaque never approved) fed the frame-tree, main-world, or execution-context origin; writes reach a provider server | `measurement/desktop/p2-policy-consequence/p2_desktop.py`, `p2_desktop.txt`, `p2_desktop_result.json` | ground truth (Origin header per button): P tuple, Q tuple, S `null`, D host; frame tree: S stored with `Origin: null`, D withheld; main world: Q stored; execution context: P and D stored only |
| §4 three policies on byte-identical objects: origin check off = package-only (admits both); blanket rejection withholds both by definition; origin-aware admits P only | `gate/final-build/logs/identical_out.txt`, `identical_stream.txt` | IDA pair (check off): both admitted, both stored with `textHash=564acfb2`; IDB pair (check on): P admitted, Q `origin-policy`. Only the origin toggle is executed; the other two policies are definitional |
| Appendix C AgentDojo proxy (summarised in §4): 42 of 78 scalar argument-value occurrences environment-only; 22 of 43 tasks (of 97); 0 extraction failures | `workload-proxy/b1-frontier/measure_unified.py` and `measure_unified_out_2026-10-15.txt` (one extraction, one field set, value- and task-level counts; lowercased, whitespace-removed substring matching; the 2026-10-12 output gives the same counts without the failure counter). Earlier scripts `measure_b1.py` / `measure_b1b.py` used two different field sets and counted an integral float under two spellings; they are kept for transparency, not cited | `value occurrences: 78 {'prompt': 31, 'env-only': 42, 'neither': 5}`; `tasks with such values: 43  with >=1 env-only: 22` |
| §5 stamp fields and OS record (`obj`, `doc`, `act`, `org`, `dig`, `src=pkg\|uid\|cert\|auth`) | `gate/patches/e3_contentshell_patch.diff` (stamp), `e2_patch.diff` (OS record + decision), `e2_patch.py`, `e2_patch2.py`, `e3_patch.py` | `PcafSecurityOriginForTree` (`RenderFrameHostImpl::FromAXTreeID` → `GetLastCommittedOrigin().Serialize()`); ledger `REF_SRC`/`OBJ_SRC`, `isTrustedBrowser`, `refAuthenticated`, `unauthenticated-stamp` |
| §5 broker replaces the submitted text with the recorded snapshot after checking it against the stamped digest (fail-closed `snapshot-mismatch`); a live reference is re-validated at decision time by re-fetching its node through the delivering browser's accessibility connection (`stale-gone` / `stale-navigated` / `stale-changed`; no connection or reply = `stale-unverified`) | `gate/src/aosp/frameworks_base_tracked.diff` (`RunAppFunctionServiceCallback.java`: `pcafFnv64Hex`, `pcafParams`, `messageBody`; `AccessibilityManagerService` / `AccessibilityWindowManager`: `pcafConnectionForWindow`, `pcafConnectionsForUid`), `gate/src/aosp/new_files/.../PcafLiveProbe.java`, `.../PcafSourceRefLedger.java` (`decide`, `REF_LOC`), `gate/src/chromium/chromium_tracked.diff` (`PcafActiveForTree`, `act=`); scripts `snapshot_fix.py`, `live_fix.py`, `live_fix2.py`, `act_fix.py` | every `*_stream.txt` admit has a `pcaf srcref snapshot … snapHash=X submittedHash=aa271503` line followed by `PCAF_COMMIT … textHash=X`; every live decision has a `LIVE-CHK … probeMicros=… -> <code> current(doc=…,act=…,org=…,dig=…)` line |
| §5 cost sentence: provider token verification 0.14–0.59 ms (1.2–1.4 ms first call after boot); live re-fetch 0.3–2.7 ms; minting not logged | `gate/final-build/logs/*_stream.txt` | `PCAF_PROVIDER … verifyMicros=…`, `LIVE-CHK … probeMicros=…`. (`cost/pcaf_latency.txt` is from an earlier HMAC-token build and is not cited) |
| §6.1 origin check off/on: P stored both; Q stored off, withheld `origin-policy` on | `gate/final-build/logs/onoff_out.txt` | four decision lines with `new_commits` |
| §6.2 binding on byte-identical objects, real broker/provider path: check off both admitted; check on P admitted, Q `origin-policy`; Q claiming P `bind-mismatch`; Q under P's grant `object-mismatch`; stored bytes = selected paragraph | `gate/final-build/logs/identical_out.txt`, `identical_stream.txt`, harness `gate/final-build/harness/f_identical.sh` | P/Q pairs with equal `dig=` but distinct `doc=`/`org=`; `storedtextHash`/`textHash` equal to the expected hashes printed at the end. (`b1b2_out.txt` section B1 is the earlier OS-ledger probe on different bytes, not cited) |
| §6.2 Table 5 non-tuple through the gate (S `null`, D host-inherited; {P} vs {P,H}) | `gate/final-build/logs/nontuple_out.txt`, harness `gate/final-build/harness/f_nontuple.sh` | `mint [MARKS] … org=null`, `mint [MARKD] … org=http://127.0.0.1:8900`; decisions under both approved sets |
| §6.3 Table 6 lifetime: script-initiated navigation in the running browser (P→P′, P→Q, top-level away) with the live call ~0.6 s after the new document's load and no forced observation → live `stale-gone`, immutable admit (original bytes); 25 s idle without navigation → live admit; re-fetch under 3 ms; `act` decided no case | `gate/final-build/logs/live_out.txt`, `live_stream.txt`, harness `gate/final-build/harness/f_live.sh` | per scenario: `live-check: … -> stale-gone node or window absent`, `decision-after-beacon: 615 / 621 / 599 ms`; S0 `-> admit current(…,act=1,…)` with `probeMicros=651`. (`b1b2_out.txt` B2 restarts the browser process to navigate and is not cited) |
| §6.3 preparation/finalization pair; §5 document identifier changes on a same-origin new document | `gate/final-build/logs/finalize_out.txt`, `finalize_stream.txt`, harness `gate/final-build/harness/f_finalize2.sh` | control: minted, admitted, 1 stored; race (frame navigated, without restart, to a new document with the same paragraph): `SRCREF-COMMIT-ABORT … armedDoc=3056… currentDoc=ED58…`, 0 references minted; never-issued id `unknown-ref`. (The earlier run that restarted the browser is in `attempts/finalize_restart_superseded/`) |
| §6.3 in-place change: both references minted on the original bytes; after the mutation the immutable reference is admitted and the original bytes stored, the live reference is withheld `stale-changed`; unmutated control: both admitted | `gate/final-build/logs/inplace_out.txt`, `inplace_stream.txt`, harness `f_inplace.sh` (+ `inplace_fix.py`) | `minted on original bytes: … yes … yes`; `mutation visible in accessibility dump`; immutable `storedtextHash=9b7debfe` (original; mutated would be `67bc3406`); `LIVE-CHK … refDig=c2ddd0ff41ce44ae … -> stale-changed current(…,dig=748cba53b4c59d63)` (digest of the mutated text) |
| §6.3 desktop: in-place leaves origin, `frameId`, `loaderId` unchanged; stale ref rejected before refresh, string reused after | `measurement/desktop/mcp-join-click/result.json`, `run.log` | `Ref … not found` before refresh; same ref string after |
| §6.4 Table 7 authenticated delivery (genuine browser with certificate pinned admit; impersonator `unauthenticated-stamp`; check off admit; wrong pin withheld) | `gate/final-build/logs/auth_out.txt`, harness `gate/final-build/harness/f_auth.sh`, app `gate/impersonator/` (its stamp is well-formed, including the browser's digest) | `src=com.example.impersonator\|<uid>\|<cert>\|…` vs `src=org.chromium.content_shell_apk\|…`; `new_commits=0` for withheld rows |
| (not cited in the paper) recovery after a withheld Q call | `gate/logs/recovery_cprime_out.txt` | direct-Q gate on/off and recovery rows |
| Limitations: pilot 0 of 24 | `live-pilot/f2_out.txt`, `f2.sh`, `parse.py`; 8/8 pilot in `gate/logs/recovery_cprime_out.txt` | per-style `Q-selected=0/6` |
| Appendix A / Table 8 standalone policy model (not the gate's code: no authenticity, caller-origin or lifetime check; origin given as input) | `gate/offline-policy/S1.java`, `S1_out.txt` | matrix with only the non-approved-origin row differing (`ADMIT` vs `ORIGIN_POLICY`) |
| Appendix B desktop probe details (identifier scope, forgery test) | `measurement/desktop/mcp-join-click/result.json` (`resolved[*].ax.nodes`: nodeId/backendDOMNodeId collide across P and Q), `initial-completed.json`; `e5-exec-context/` | — |

## 4. How to re-run what can be re-run without the research image

- Desktop probes (`e0_py.py`, `e1_desktop.py`, `e1c_frames.py`, `e1d_originhdr.py`, `e4_crosssite.py`, `e5_ctxorigin.py`): `python3 <script> <path-to-chromium-153-binary>`; each starts its own loopback servers (ports 89xx) and prints the same sections as the stored `.txt`. Playwright-Python 1.63.0 with browser build 1243. `e0_mcp.cjs` and `mcp-join-click/probe.cjs` need Node and the pinned `package-lock.json`.
- Stock Android collector (A3): install the public-API accessibility service from the base-fixture collector source (`standalone_WebOriginDumpService.java`), serve `extended-fixture/{host,a,b}` with `srv.py` on ports 8900–8902, `adb reverse` them, and run `f3e1.sh` on a stock `google_apis` Android 16 AVD with System WebView Shell. Expected: the counts in Table 9, column "Ext. A3".
- AgentDojo proxy: in an environment with `agentdojo` installed (0.1.35, suites v1), `python workload-proxy/b1-frontier/measure_unified.py`; expected output in `measure_unified_out_2026-10-15.txt`. (`measure_b1.py` / `measure_b1b.py` are superseded and not cited.)
- Offline policy function: `javac S1.java && java S1`.
- Gate experiments require the modified AOSP image and the patched `content_shell`: apply `gate/src/aosp/frameworks_base_tracked.diff` and copy `gate/src/aosp/new_files/` onto frameworks/base at the revision in `gate/src/REVISIONS.txt`, apply `gate/src/chromium/chromium_tracked.diff` to Chromium a1cdd79d, then run `gate/final-build/harness/run_all3.sh` (build the impersonator in-tree from `gate/impersonator/` with `m PcafImpersonator`). The agent test and provider sources the harnesses run are in `apps/` (curated subset of two larger projects, not buildable alone; see `apps/README.md`). Logs are included for every condition in the paper.

## 5. What is not claimed

No defense rate, no exploit of a shipping agent, no same-origin-policy bypass, no vulnerability in Chromium or Android. The default behaviours measured here (snapshots without origins, URL-derived DevTools frame origins) are properties of interfaces that were not specified to carry origins. Live-pilot logs do not exercise the threat or the gate. Native-application (non-web) results from a companion prototype are not part of this artifact and are never pooled with these results.
