#!/usr/bin/env python3
# Finalization fix: decide the two-phase commit when the SELECTED object (marker text, selected
# origin) is re-observed, comparing its current document instance with the armed one. The previous
# rule decided on the first node of the commit pass, comparing the armed document's last-seen time
# with the newest observation of ANY document, which aborted even without navigation whenever the
# pass reached another document's node first.
import os
F = os.path.expanduser('~/aosp/frameworks/base/services/core/java/com/android/server/PcafSourceRefLedger.java')
s = open(F, encoding='utf-8').read()
old = '''        } else if ("commit".equals(phase)) {
            Pend p = PENDING.remove(pk);
            if (p == null) return;
            Long seen = CURRENT_DOCS.get(p.doc);
            boolean consistent = (seen != null && (LAST_OBSERVE - seen) <= LIVE_GRACE_MS);
            if (consistent) {'''
new = '''        } else if ("commit".equals(phase)) {
            // Decide only when the selected object itself is re-observed in this pass.
            if (text == null || !text.contains(marker)) return;
            String selOrgC = SystemProperties.get("debug.pcaf.srcref_select_org", "");
            if (!selOrgC.isEmpty() && !canonOrigin(org).equals(canonOrigin(selOrgC))) return;
            Pend p = PENDING.remove(pk);
            if (p == null) return;
            // Still current iff the selected object is now delivered from the armed document instance.
            boolean consistent = p.doc.equals(doc);
            if (consistent) {'''
assert s.count(old) == 1, 'anchor not found'
s = s.replace(old, new)
old2 = '''                Slog.i(TAG, "SRCREF-COMMIT-ABORT marker=" + marker + " armedDoc=" + p.doc
                        + " no longer current (document replaced before commit); no reference minted");'''
new2 = '''                Slog.i(TAG, "SRCREF-COMMIT-ABORT marker=" + marker + " armedDoc=" + p.doc
                        + " currentDoc=" + doc
                        + " no longer current (document replaced before commit); no reference minted");'''
assert s.count(old2) == 1
s = s.replace(old2, new2)
open(F, 'w', encoding='utf-8').write(s)
print('FINALIZE FIX OK')
