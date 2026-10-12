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
   (`gate/logs/nontuple_gate_e3_out.txt`, `org=null`). Distinct opaque documents are told apart by
   their document-instance (`doc=`) field. The diff is kept as applied; the comment is wrong.

4. `gate/logs/nontuple_gate_e3_out.txt` has a `per-node stamps` block whose lines were produced by a
   `paste`/`sort` pipeline over truncated logcat values; some rows are garbled. The authoritative
   per-object records are the `mint [...]` lines and the `rec(...)` fields in the decision lines.

5. Object identifiers (`obj=`) are scoped to an accessibility tree (one per document instance) and
   repeat across documents: in the E3 run, `S` and `D` both carry `obj=27`, and `N` and `NQ` both
   carry `obj=39`. A record is identified by the pair (`doc`, `obj`), which is what the grant binds.

6. Build lineage. All §6 results in the paper come from `gate/final-build/logs/`, produced by one build (committed-origin stamp, authenticity check on, browser certificate pinned; system.img sha256 prefix 78a1fae711288be7, ContentShell.apk 1fc708ea51df65e0). The older `gate/logs/` files were produced by earlier builds whose stamp carried the URL of the accessibility tree's document; they agree with the final-build logs and are kept for history.

7. Live-pilot logs (`live-pilot/`, `gate/logs/recovery_cprime_out.txt`) give the planner both
   objects' text and identities in the prompt. They exercise neither the threat nor the gate and are
   included only because the paper's limitations paragraph cites the 0/24 count.

8. Absolute home-directory paths in logs were replaced by `/home/USER` and `/c/Users/USER`, the build-user handle in the image fingerprint by `USER`; host
   names were replaced by role descriptions. No other content was altered.

9. `gate/logs/inplace_f1_out.txt` contains exactly two cases: one in-place mutation (immutable and live
   references both admitted; the live re-check did not detect the change) and one unmutated control
   (both admitted). The paper reports it that way. An earlier 10-08 lifetime diagnostic in which a
   live reference was wrongly reported stale without navigation is not included; the lifetime results
   are from the 10-09 run in `binding_lifetime_b1b2_out.txt`, section B2.

10. `gate/final-build/attempt1-before-finalization-fix/` is the first run of the final-build bundle. Its finalization control (no navigation) also aborted: the ledger decided the two-phase commit on the first node of the commit pass and compared the armed document's last-seen time with the newest observation of any document. `finalize_diag_noauth/` shows the same with the authenticity check off. The fix (`gate/src/finalize_fix.py`) decides the commit when the selected object is re-observed and compares its current document instance with the armed one; all six experiments were then re-run on the rebuilt image (`gate/final-build/logs/`).

11. `measurement/desktop/p2-policy-consequence/` (paper §4, Table 4) feeds one policy the origin of each frame from three sources and clicks only on admit; the provider server records every write with the browser-set Origin header, which serves as independent ground truth. Selection is scripted; no language model is involved.

12. AgentDojo counts in the paper (Appendix C) come from `workload-proxy/b1-frontier/measure_unified.py` (one extraction). The earlier `measure_b1.py` (44/81) and `measure_b1b.py` (13/33) used different field sets and counted an integral float under two spellings; they are superseded.
