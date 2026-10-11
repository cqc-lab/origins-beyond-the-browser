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

6. Build lineage of the gate logs. `onoff_out.txt`, `binding_lifetime_b1b2_out.txt`,
   `finalization_race_out.txt`, `inplace_f1_out.txt`, `recovery_cprime_out.txt`, and
   `authenticated_stamp_e2_*` were produced with the earlier `content_shell` patch whose stamp
   carried the URL of the accessibility tree's document (`GetTreeData().url`). For the tuple origins
   used in those runs this equals the committed origin. Only `nontuple_gate_e3_*` was produced with
   the committed-origin stamp (`RenderFrameHost::GetLastCommittedOrigin`, patch in
   `gate/patches/e3_contentshell_patch.diff`).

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
