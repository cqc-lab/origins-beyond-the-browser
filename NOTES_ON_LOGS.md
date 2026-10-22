# Notes on specific log files (read before interpreting)

These notes record known quirks in the raw logs so that a reader does not misread them. Nothing here changes a number in the paper.

1. `measurement/desktop/e1-nontuple/e1_desktop_1243.txt`, line 43, prints
   `origin/host/URL substrings in ai snapshot: True`. That run used an early substring check whose
   pattern matched the words "origin" / "url" inside the fixture's own marker text
   ("cross-origin", "same-url"). It does **not** indicate an origin or URL in the snapshot. The
   corrected check (`127.0.0.1|http:|about:`) is in `e1_desktop_1243_b.txt`, line 43 (`False`), and
   in `e4-crosssite/e4_crosssite.txt`. The snapshot bodies in both files are identical. We keep the
   first file because its CDP AX key union and frame-tree output are the ones cited.

2. `measurement/desktop/e4-crosssite/e4_crosssite.txt` labels the top frame
   `OOPIF (own session)`. This is a script artifact: `new_cdp_session(main_frame)` succeeds for the
   main frame as well, and the script used success of that call as its OOPIF test. The top frame is
   not an out-of-process iframe. The five child frames labelled the same way are genuine OOPIFs
   (confirmed by the `Target.getTargets` listing in the same file).

3. `gate/patches/e3_contentshell_patch.diff`, `gate/patches/e3_patch.py`, and
   `gate/src/chromium/chromium_tracked.diff` contain a comment saying the opaque-origin nonce is
   appended to the stamp. The appended code looks for the substring `(nonce ` in
   `url::Origin::GetDebugString`, which does not match the debug format of this Chromium revision,
   so **no nonce was ever appended**; opaque origins are stamped as `null`, as the paper states
   (`gate/final-build/logs/nontuple_out.txt`, `org=null`). Distinct opaque documents are told apart by
   their document-instance (`doc=`) field. The code is kept as applied; the comment is wrong.

4. The `per-node stamps (text | org | url)` blocks in `gate/final-build/logs/nontuple_out.txt` and
   `gate/logs/nontuple_gate_e3_out.txt` were produced by a `paste`/`sort` pipeline over truncated logcat
   values; text and origin columns are misaligned. The authoritative per-object records are the
   `mint [...]` lines and the `rec(...)` fields in the decision lines.

5. Object identifiers (`obj=`) are scoped to an accessibility tree (one per document instance) and
   repeat across documents: in `gate/final-build/logs/nontuple_out.txt` the top-level `Q` record and `D`
   both carry `obj=8`. A record is identified by the pair (`doc`, `obj`).

6. Build lineage. All §6 results in the paper come from `gate/final-build/logs/`, produced by one build
   (committed-origin stamp with the active-document field, authenticity check on, browser certificate
   pinned, broker snapshot substitution, decision-time live re-validation, mediation fix of item 23;
   system.img sha256 prefix b4fc6471c3165338, booted `system-qemu.img` c33aa7c07a63e9ea, ContentShell.apk
   41d5af533196cc67).
   Harness headers log the `system.img` hash; the emulator boots the `system-qemu.img` that the same
   build produces from it (`harness/boot_emu.sh`). Earlier bundles:
   - `gate/final-build/history/2026-10-16-live-revalidation/` (system.img 248c42aa15bf738d, system-qemu 05393892d93e3b02): the
     same decisions for every cited condition, before the mediation fix (a call naming no reference skipped
     the gate; an empty grant skipped check 1; an internal gate error fell through to the provider). Its
     `logs/finalize_out.txt` is the 2026-10-22 run of `f_finalize2.sh` on that build.
   - `gate/final-build/history/2026-10-15-snapshot-substitution/` (system.img 55533aa76416f4dd,
     ContentShell 1fc708ea51df65e0 without the `act` field): the same admit/withhold decisions, except
     that its live check was the two-second observation-gap heuristic (in-place: live admitted) and its
     B2 live rows carry `stale-navigated` where the current build reports `stale-gone`.
   - `gate/final-build/history/2026-10-12-logged-digest-only/` (system.img 78a1fae711288be7, ContentShell
     1fc708ea51df65e0): same decisions, but its broker only logged the record digest as `transmit=` and
     passed the submitted text to the provider, so every commit there has `textHash=aa271503` (the
     harness's message). Its first attempt ran on a third image (aecf63c0b9afa7bb, item 10).
   - `gate/logs/`: earlier per-experiment logs. All but `nontuple_gate_e3_*` were produced by builds whose
     stamp carried the URL of the accessibility tree's document; `nontuple_gate_e3_*` already used the
     committed-origin stamp. Kept for history, not cited.

7. Live-pilot logs (`live-pilot/`, `gate/logs/recovery_cprime_out.txt`) give the planner both
   objects' text and identities in the prompt. They exercise neither the threat nor the gate.
   `live-pilot/` is included because the paper's limitations cite its 0/24 count;
   `recovery_cprime_out.txt` (with an 8/8 run) is not cited.

8. Anonymization and normalization. Absolute home-directory paths were replaced by `/home/USER` and
   `/c/Users/USER`, the build-user handle in the image fingerprint by `USER`, and host names by role
   descriptions. The signing-certificate digest of a personal debug key that signed an earlier impersonator
   build is replaced by `<debug-key-cert-sha256>` (the current impersonator is signed with the AOSP test
   key, digest `a40da80a…`, shown in full). All wall-clock timestamps (logcat, web-server logs,
   `date -Iseconds`, diff headers, `ls` times) were converted from the hosts' local time (UTC+9) to UTC;
   epoch values were already UTC and are unchanged, so the decision-after-beacon arithmetic in
   `live_out.txt` still holds. Source comments were normalized (item 21). No other content was altered.

9. `gate/logs/inplace_f1_out.txt` (history, not cited) contains two cases, both admitted. Its header says
   "a live reference additionally requires the object unchanged (document-instance AND bytes)", which the
   ledger of that time did not implement: its live check tested document presence only (two-second
   observation gap, `LIVE_GRACE_MS`). Moreover its live reference was minted after the mutation
   (`live ref=pcaf-s3 approved-dig=748cba53b4c59d63`, the digest of the mutated text; the same late-mint
   defect as item 14), so that run tests nothing about in-place change. The cited lifetime and in-place
   results are `gate/final-build/logs/live_out.txt` and `inplace_out.txt` (item 16).

10. `gate/final-build/history/2026-10-12-logged-digest-only/attempt1-before-finalization-fix/` is the
    first run of that bundle, on image aecf63c0b9afa7bb. Its finalization control (no navigation) also
    aborted: the ledger decided the two-phase commit on the first node of the commit pass and compared the
    armed document's last-seen time with the newest observation of any document. `finalize_diag_noauth/`
    shows the same with the authenticity check off (its header's `auth=1` is a static label; the script
    sets `debug.pcaf.srcref_auth 0`). The fix (`gate/src/finalize_fix.py`) decides the commit when the
    selected object is re-observed and compares its current document instance with the armed one; all six
    experiments were then re-run on the rebuilt image (that bundle's `logs/`).

11. `measurement/desktop/p2-policy-consequence/` (paper §4, Table 4) feeds one policy the origin of each
    frame from three sources and clicks only on admit; the provider server records every write with the
    browser-set Origin header, which serves as independent ground truth. Selection is scripted; no
    language model is involved.

12. AgentDojo counts in the paper (Appendix C) come from `workload-proxy/b1-frontier/measure_unified.py`
    (one extraction; outputs dated 2026-10-12 and 2026-10-15, same counts). Superseded and not cited:
    `measure_b1.py` (44/81) and `measure_b1b.py` (13/33), which used different field sets and counted an
    integral float under two spellings; `b1-frontier/frontier_measurement.txt` (the same 44/81 = 54.3 % and
    13 = 39.4 %); and `workload-proxy/adojo_detail.py` with `adojo_detail_out_rerun_2026-10-11.txt` (a third
    count, 57 instances). The AgentDojo task prompts and fixture data quoted in these outputs (e.g.
    benchmark e-mail addresses) belong to the benchmark (MIT, `LICENSES/AgentDojo-MIT.txt`).

13. Snapshot substitution (2026-10-15). On admit, the broker (`RunAppFunctionServiceCallback`) replaces
    the request's `messageBody` with the bytes the OS recorded for the selected object, after checking that
    their digest equals the browser-stamped digest (a mismatch, or a failure to build the substituted
    request, is withheld; it never falls back to the submitted text), and recomputes the argument digest
    carried in the OS token (the provider does not compare it, item 19). The `pcaf srcref snapshot` line
    logs `snapHash` (Java `String.hashCode` of the substituted text) and `submittedHash`; the provider's
    `PCAF_COMMIT` line logs `textHash` of what it stored. The text digest is a 64-bit FNV-1a-style hash over
    UTF-16 code units whose offset constant is the Chromium patch's `1469598103934665603` (not the standard
    FNV offset); it is not collision-resistant. `gate/src/snapshot_fix.py` first inserted the standard
    offset, which was corrected by hand before the build (`gate/src/REVISIONS.txt`); the script now carries
    the corrected constant.

14. `gate/final-build/history/2026-10-15-snapshot-substitution/attempts/` (same build as that bundle):
    - `inplace_attempt1_latemint/`: the page mutated 15 s after load and the live reference was minted after
      the mutation (approved digest `748cba53…` = digest of the mutated text), so that run does not test a
      mutation after minting. The harness was fixed (`inplace_fix.py`: mutation at 40 s, abort unless both
      references denote the original bytes, mutation confirmed in the accessibility dump) and re-run;
      the current `harness/f_inplace.sh` already contains these edits.
    - `auth_attempt1_sha256imp/`: the old impersonator stamped a SHA-256 of its text, which the new
      snapshot check rejects (T3 withheld as `snapshot-mismatch`). To keep T3 a test of the authenticity
      check alone, the impersonator now writes the browser's digest (`gate/impersonator/`), i.e. a stronger
      attacker. This attempt's `pcaf_stream.txt` also continued into the following nontuple run (stream
      process not stopped); lines after 10-14 21:21:26 (UTC) belong to that run.
    - `auth_attempt2_notinstalled/`: the first in-tree impersonator build lacked `classes.dex` (system-app
      dexpreopt) and was not installed, so T2/T3 were skipped. Rebuilt with `dex_preopt` disabled and re-run.

15. Ledger references are minted per observing uid, so one selection can mint two references (the agent's
    accessibility service and the `uiautomator` dump used to force observation). Harnesses use the last
    one; decisions do not depend on which. The ledger also mints at most one reference per (marker, origin)
    within its 180 s TTL, so harnesses that mint repeatedly use a distinct marker per condition.

16. Live re-validation (2026-10-16). The two-second observation-gap heuristic is gone. At mint the ledger
    records where the node lives (window id, accessibility node id) next to the delivering app's uid; at
    decision time `PcafLiveProbe` (system_server) fetches that node again through the interaction
    connection of the recorded window, or, because window ids are reassigned when accessibility is toggled,
    of any window the same uid currently has registered, and the ledger compares the browser's current stamp
    with the record: node absent -> `stale-gone`; other document, inactive document (`act=0`, new stamp
    field from `act_fix.py`), or other origin -> `stale-navigated`; other digest -> `stale-changed`; no
    connection of that uid or no reply within 1.5 s -> `stale-unverified`. Immutable references are
    unaffected.
    - `logs/live_out.txt` navigates by script in the running browser (frame `src`, top-level `location`;
      cross-document navigations, although the harness's own header calls them "in-page"), never by
      restarting the browser, and calls right after the new document's load beacon with no forced
      observation; `decision-after-beacon` combines the server log time with the emulator's decision time
      and the measured host-emulator clock offset. In every navigation case the old node was already absent,
      so neither the document comparison nor `act=0` decided a live case (the document comparison does
      decide in finalization, item 18).
    - Two development runs of `f_live.sh` were not kept: (1) the probe looked up only the recorded window
      id, which had been reassigned after the instrumented call toggled accessibility, so the no-navigation
      control was wrongly withheld (`stale-gone`, 16 µs, no connection) -> fixed by the uid-based lookup
      (`live_fix2.py`); (2) S1–S3 minted nothing because all scenarios reused one marker (TTL rule above) ->
      per-scenario markers. `gate/final-build/history/2026-10-16-live-revalidation/attempts/live_dev3_superseded/` is the third development run, with the same
      outcome as `logs/live_out.txt`.
    - `gate/final-build/history/2026-10-16-live-revalidation/attempts/ablation_INVALID_same_booted_image/` (with `harness/f_ablation.sh` there): an attempt to run
      `f_live.sh` on the previous (heuristic) build by swapping `system.img` only. The emulator boots
      `system-qemu.img`, so it ran the current build (its LIVE-CHK lines show the probe). Invalid and not
      cited; no heuristic-vs-probe comparison is claimed.
    - `gate/final-build/history/2026-10-16-live-revalidation/logs/b1b2_out.txt` section B2 "navigates" by restarting the browser process; with the probe the old
      window's node is gone (`stale-gone`). Its B1 section is an earlier ledger-only probe. Neither is cited.

17. Measurement files that are not the source of a paper number, and environment facts:
    - `measurement/android/extended-fixture/stock/out.txt`: its marker/boundary/key/URL summary sections
      are empty and its "origin-key occurrences" line uses a different grep pattern. Table 9 counts come from
      `stock/a11ydump_full.log` (and `a11ydump_full_aosp.log` for the research image; that run's own
      summary `out_aosp.txt` is not included).
    - `measurement/desktop/mcp-join-click/setup-invalid-tool-arguments.log`: an earlier MCP run whose tool
      arguments were malformed (0 records); superseded by `run.log` / `result.json`.
      `initial-completed.json` is an earlier complete run with the same snapshot (other ports), not cited.
    - The research image's fingerprint reads `emu64x:Baklava/CP2A.260605.016` (release codename);
      `ro.build.version.sdk=37` and `ro.build.version.release=17` (`ENVIRONMENT_EVIDENCE.txt`).
    - A3 adds a separately installed System WebView Shell host (`f3e1.sh` installs it) besides the
      collector.
    - Unreferenced but harmless: `measurement/android/extended-fixture/uiautomator_aosp.xml` (a raw
      uiautomator dump of the research-image run).

18. Finalization. `logs/finalize_out.txt` is `harness/f_finalize2.sh` on the same build
    (`harness/run_all4.log`): between preparation and finalization the frame navigates by
    script, without restarting the browser, to a new document that contains the same selected paragraph, so
    the object is re-observed and the document-instance comparison decides
    (`SRCREF-COMMIT-ABORT … armedDoc=33A2… currentDoc=381B…`). This also shows the document identifier
    changing on a same-origin new document. The earlier run (`gate/final-build/history/2026-10-16-live-revalidation/attempts/finalize_restart_superseded/`,
    with `harness/run_finalize.log` and `harness/f_finalize.sh` there) restarted the browser on a document without the
    selected text, so the object was never re-observed and the comparison did not run.
    `f_nontuple.sh` reuses the emulator that `f_auth.sh` booted (every other harness boots it fresh), so
    the first two lines of `logs/nontuple_stream.txt` are auth's T4 decision replayed from the logcat
    buffer, and nontuple's commit counter continues from auth's.

19. `apps/` holds the agent-test and provider sources the gate harnesses run (curated and partly excerpted;
    `apps/README.md`). The provider verifies an Ed25519-signed OS token (function binding, freshness) and
    does not compare the token's argument digest with the delivered arguments; grant-scope checks exist only
    in `gate/offline-policy/S1.java`. The OS-side signing key in
    `gate/src/aosp/new_files/.../appfunctions/PcafToken.java` is a demo key pair for the emulator image
    (the provider holds only its public half); it is not used anywhere else and must not be used outside
    this prototype.

20. `cost/pcaf_latency.txt` holds component timings from an earlier build that signed tokens with HMAC; it
    is superseded and not cited. The paper's cost figures come from `verifyMicros` and `probeMicros` in
    `gate/final-build/logs/*_stream.txt`.

21. Source comments in `gate/`, `apps/`, and the collector copy in `measurement/android/base-fixture/` were normalized for review: internal project codenames were
    removed and the AppFunctions attribution is described neutrally as caller-supplied. Code is unchanged
    (the diffs apply as before). The authored file `PcafToken.java` carried an AOSP template copyright line,
    now replaced by "The authors (anonymized for review)". `apps/agent/*.EXCERPT.kt` omit parts that no
    harness runs (apps/README.md).

22. `gate/src/aosp/untracked_files.txt` lists the ten files added to frameworks/base (including
    `PcafLiveProbe.java`); `new_files/` contains exactly these.

23. Mediation fix (2026-10-22, `gate/src/mediation_fix.py`). While the gate is enabled
    (`debug.pcaf.srcref=1`) the broker decides every call it routes: a call naming no reference is withheld
    as `no-ref`, a call whose grant names no reference as `no-grant` (check 1 is no longer skipped), and an
    internal gate error as `gate-error` instead of falling through to the provider. `debug.pcaf.srcref_fault=1`
    is a test hook that injects such an error. `logs/mediation_out.txt` (`harness/f_mediation.sh`) runs the
    six cases on a fresh boot; M1 is issued before the harness ever sets `debug.pcaf.call_ref` or
    `debug.pcaf.grant_ref`, so the request genuinely names no reference (the header prints both as empty).
    This covers calls through the AppFunctions broker; other platform interfaces are not mediated. All other
    §6 experiments were re-run on the same build and give the same decisions as before.
