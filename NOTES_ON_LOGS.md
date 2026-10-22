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

3. `gate/patches/e3_contentshell_patch.diff` contains a comment saying the opaque-origin nonce is
   appended to the stamp. The appended code looks for the substring `(nonce ` in
   `url::Origin::GetDebugString`, which does not match the debug format of this Chromium revision,
   so **no nonce was ever appended**; opaque origins are stamped as `null`, as the paper states
   (`gate/final-build/logs/nontuple_out.txt`, `org=null`). Distinct opaque documents are told apart by
   their document-instance (`doc=`) field. The diff is kept as applied; the comment is wrong.

4. `gate/logs/nontuple_gate_e3_out.txt` has a `per-node stamps` block whose lines were produced by a
   `paste`/`sort` pipeline over truncated logcat values; some rows are garbled. The authoritative
   per-object records are the `mint [...]` lines and the `rec(...)` fields in the decision lines.

5. Object identifiers (`obj=`) are scoped to an accessibility tree (one per document instance) and
   repeat across documents: in the E3 run, `S` and `D` both carry `obj=27`, and `N` and `NQ` both
   carry `obj=39`. A record is identified by the pair (`doc`, `obj`), which is what the grant binds.

6. Build lineage. All §6 results in the paper come from `gate/final-build/logs/`, produced by one build (committed-origin stamp with the active-document field, authenticity check on, browser certificate pinned, broker snapshot substitution, decision-time live re-validation; system.img sha256 prefix 248c42aa15bf738d, booted `system-qemu.img` 05393892d93e3b02, ContentShell.apk 41d5af533196cc67). Harness headers log the `system.img` hash; the emulator boots the `system-qemu.img` that the same build produces from it. `gate/final-build/history/2026-10-15-snapshot-substitution/` is the previous bundle (system.img 55533aa76416f4dd): the same decisions except that its live check was the two-second observation-gap heuristic (in-place: live admitted). `gate/final-build/history/2026-10-12-logged-digest-only/` is the bundle before that (system.img 78a1fae711288be7): same decisions, but its broker only logged the record digest as `transmit=` and passed the submitted text to the provider, so every commit there has the same `textHash=aa271503` (the harness's message). The older `gate/logs/` files were produced by earlier builds whose stamp carried the URL of the accessibility tree's document; they are kept for history.

7. Live-pilot logs (`live-pilot/`, `gate/logs/recovery_cprime_out.txt`) give the planner both
   objects' text and identities in the prompt. They exercise neither the threat nor the gate and are
   included only because the paper's limitations paragraph cites the 0/24 count.

8. Absolute home-directory paths in logs were replaced by `/home/USER` and `/c/Users/USER`, the build-user handle in the image fingerprint by `USER`; host
   names were replaced by role descriptions. No other content was altered.

9. `gate/logs/inplace_f1_out.txt` (history) contains exactly two cases: one in-place mutation (immutable and live
   references both admitted) and one unmutated control (both admitted). Its comment that the live path
   "re-checks" the bytes is wrong: the ledger's live check (`PcafSourceRefLedger.decide`) tests document
   presence only (two-second observation gap, `LIVE_GRACE_MS`) and never compares bytes. That was true up to
   the 2026-10-15 bundle; the current build replaces it with decision-time re-validation (item 16). The lifetime results the paper cites are in
   `gate/final-build/logs/live_out.txt` and `inplace_out.txt`.

10. `gate/final-build/history/2026-10-12-logged-digest-only/attempt1-before-finalization-fix/` is the first run of the final-build bundle. Its finalization control (no navigation) also aborted: the ledger decided the two-phase commit on the first node of the commit pass and compared the armed document's last-seen time with the newest observation of any document. `finalize_diag_noauth/` shows the same with the authenticity check off. The fix (`gate/src/finalize_fix.py`) decides the commit when the selected object is re-observed and compares its current document instance with the armed one; all six experiments were then re-run on the rebuilt image (that bundle's `logs/`, now under `gate/final-build/history/2026-10-12-logged-digest-only/logs/`).

11. `measurement/desktop/p2-policy-consequence/` (paper §4, Table 4) feeds one policy the origin of each frame from three sources and clicks only on admit; the provider server records every write with the browser-set Origin header, which serves as independent ground truth. Selection is scripted; no language model is involved.

12. AgentDojo counts in the paper (Appendix C) come from `workload-proxy/b1-frontier/measure_unified.py` (one extraction). The earlier `measure_b1.py` (44/81) and `measure_b1b.py` (13/33) used different field sets and counted an integral float under two spellings; they are superseded.

13. Snapshot substitution (2026-10-15). On admit, the broker (`RunAppFunctionServiceCallback`) now replaces the
    request's `messageBody` with the bytes the OS recorded for the selected object, after checking that their
    digest equals the browser-stamped digest (a mismatch, or a failure to build the substituted request, is
    withheld; it never falls back to the submitted text), and recomputes the argument digest bound into the
    provider's OS token. The `pcaf srcref snapshot` line logs `snapHash` (Java `String.hashCode` of the
    substituted text) and `submittedHash`; the provider's `PCAF_COMMIT` line logs `textHash` of what it stored.
    The text digest is a 64-bit FNV-1a-style hash over UTF-16 code units whose offset constant is the
    Chromium patch's `1469598103934665603` (not the standard FNV offset); it is not collision-resistant.

14. `gate/final-build/history/2026-10-15-snapshot-substitution/attempts/` (same build as that bundle's `logs/`):
    - `inplace_attempt1_latemint/`: the page mutated 15 s after load and the live reference was minted after
      the mutation (approved digest `748cba53…` = digest of the mutated text), so that run does not test a
      mutation after minting. The harness was fixed (`inplace_fix.py`: mutation at 40 s, abort unless both
      references denote the original bytes, mutation confirmed in the accessibility dump) and re-run.
    - `auth_attempt1_sha256imp/`: the old impersonator stamped a SHA-256 of its text, which the new
      snapshot check rejects (T3 withheld as `snapshot-mismatch`). To keep T3 a test of the authenticity check
      alone, the impersonator now writes the browser's digest (`gate/impersonator/`), i.e. a stronger
      attacker. This attempt's `pcaf_stream.txt` also continued into the following nontuple run (stream
      process not stopped); lines after 06:21:26 belong to that run.
    - `auth_attempt2_notinstalled/`: the first in-tree impersonator build lacked `classes.dex` (system-app
      dexpreopt) and was not installed, so T2/T3 were skipped. Rebuilt with `dex_preopt` disabled and re-run.

15. Ledger references are minted per observing uid, so one selection can mint two references (the agent's
    accessibility service and the `uiautomator` dump used to force observation). Harnesses use the last one;
    decisions do not depend on which. The ledger also mints at most one reference per (marker, origin) within
    its 180 s TTL, so harnesses that mint repeatedly use a distinct marker per condition.

16. Live re-validation (2026-10-16). The two-second observation-gap heuristic is gone. At mint the ledger
    records where the node lives (window id, accessibility node id) next to the delivering app's uid; at
    decision time `PcafLiveProbe` (system_server) fetches that node again through the interaction connection
    of the recorded window, or, because window ids are reassigned when accessibility is toggled, of any window
    the same uid currently has registered, and the ledger compares the browser's current stamp with the
    record: node absent -> `stale-gone`; other document, inactive document (`act=0`, new stamp field from
    `act_fix.py`), or other origin -> `stale-navigated`; other digest -> `stale-changed`; no connection of
    that uid or no reply within 1.5 s -> `stale-unverified`. Immutable references are unaffected.
    - `logs/live_out.txt` navigates by script in the running browser (frame `src`, top-level `location`; these
      are cross-document navigations, not same-document "in-page" ones), never by restarting the
      browser, and calls right after the new document's load beacon with no forced observation;
      `decision-after-beacon` combines the server log time with the emulator's decision time and the measured
      host-emulator clock offset. In every navigation case the old node was already absent, so `act=0` decided
      no case.
    - Two development runs of `f_live.sh` were not kept: (1) the probe looked up only the recorded window id,
      which had been reassigned after the instrumented call toggled accessibility, so the no-navigation control
      was wrongly withheld (`stale-gone`, 16 µs, no connection) -> fixed by the uid-based lookup
      (`live_fix2.py`); (2) S1–S3 minted nothing because all scenarios reused one marker (TTL rule above) ->
      per-scenario markers. `attempts/live_dev3_superseded/` is the third development run, with the same
      outcome as `logs/live_out.txt`.
    - `attempts/ablation_INVALID_same_booted_image/`: an attempt to run `f_live.sh` on the previous
      (heuristic) build by swapping `system.img` only. The emulator boots `system-qemu.img`, so it ran the
      current build (its LIVE-CHK lines show the probe). Invalid and not cited; no heuristic-vs-probe
      comparison is claimed.
    - `logs/b1b2_out.txt` section B2 "navigates" by restarting the browser process; with the probe the old
      window's node is gone (`stale-gone`). The paper cites `live_out.txt` instead.

17. Measurement files that are not the source of a paper number:
    - `measurement/android/extended-fixture/stock/out.txt`: its marker/boundary/key/URL summary sections are
      empty and its "origin-key occurrences" line uses a different grep pattern. Table 9 counts come from
      `stock/a11ydump_full.log` (and `a11ydump_full_aosp.log` for the research image).
    - `measurement/desktop/mcp-join-click/setup-invalid-tool-arguments.log`: an earlier MCP run whose tool
      arguments were malformed (0 records); superseded by `run.log` / `result.json`.
    - The research image's fingerprint reads `emu64x:Baklava/CP2A.260605.016` (release codename);
      `ro.build.version.sdk` is 37 and `ro.build.version.release` 17 on the same tree.
    - A3 adds a separately installed System WebView Shell host (`f3e1.sh` installs it) besides the collector.

18. Finalization (2026-10-22). `logs/finalize_out.txt` is `harness/f_finalize2.sh` on the same build: between
    preparation and finalization the frame navigates by script, without restarting the browser, to a new
    document that contains the same selected paragraph, so the object is re-observed and the document-instance
    comparison decides (`SRCREF-COMMIT-ABORT … armedDoc=3056… currentDoc=ED58…`). This also shows the
    document identifier changing on a same-origin new document. The earlier run
    (`attempts/finalize_restart_superseded/`) restarted the browser on a document without the selected text, so
    the object was never re-observed and the comparison did not run. `f_nontuple.sh` reuses the emulator that
    `f_auth.sh` booted; every other harness boots it fresh.

19. `apps/` holds the agent-test and provider sources the gate harnesses run (curated; `apps/README.md`).
    The provider verifies an Ed25519-signed OS token (function binding, freshness) and does not compare the
    token's argument digest with the delivered arguments; grant-scope checks exist only in
    `gate/offline-policy/S1.java`.
