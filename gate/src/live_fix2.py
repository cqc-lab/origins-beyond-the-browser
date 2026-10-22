#!/usr/bin/env python3
# Live re-validation, part 2: the record binds (delivering browser uid, accessibility node id); the
# window id is only a locator. Window ids are reassigned when accessibility is toggled (the browser
# re-registers its interaction connection), so the probe tries the recorded window first and then
# every connection currently registered by the same uid.
#   no connection registered by that uid  -> unverified (fail closed)
#   remote dead                          -> gone
#   no candidate returns the node        -> gone
import os
A = os.path.expanduser('~/aosp/frameworks/base/services')
LEDGER = A + '/core/java/com/android/server/PcafSourceRefLedger.java'
AWM = A + '/accessibility/java/com/android/server/accessibility/AccessibilityWindowManager.java'
AMS = A + '/accessibility/java/com/android/server/accessibility/AccessibilityManagerService.java'
PROBE = A + '/accessibility/java/com/android/server/accessibility/PcafLiveProbe.java'

def edit(path, pairs):
    s = open(path, encoding='utf-8').read()
    for a, b in pairs:
        assert s.count(a) == 1, (path, a[:70], s.count(a))
        s = s.replace(a, b)
    open(path, 'w', encoding='utf-8').write(s)

edit(LEDGER, [
 ('''        /** null = no reply in time (unverified); found=false = node or window no longer exists. */
        Probed fetch(int windowId, long sourceNodeId);''',
  '''        /** null = cannot verify (no connection of that uid, or no reply in time);
         *  found=false = the delivering app no longer has the node. */
        Probed fetch(int windowId, long sourceNodeId, int srcUid);'''),
 ('''                Probed pr = (probe == null || winId < 0) ? null : probe.fetch(winId, nodeId);''',
  '''                Probed pr = (probe == null || winId < 0) ? null
                        : probe.fetch(winId, nodeId, recordedSrcUid(r.refId));'''),
 ('''                    why = probe == null ? "no probe" : (winId < 0 ? "no location" : "no reply");''',
  '''                    why = probe == null ? "no probe"
                            : (winId < 0 ? "no location" : "no connection or no reply");'''),
])

edit(AWM, [
 ('''    public RemoteAccessibilityConnection getConnectionLocked(int userId, int windowId) {''',
  '''    /** PCAF: interaction connections currently registered by an app uid (global and user). */
    java.util.List<RemoteAccessibilityConnection> pcafConnectionsForUidLocked(int userId, int uid) {
        final java.util.ArrayList<RemoteAccessibilityConnection> out = new java.util.ArrayList<>();
        for (int i = 0; i < mGlobalInteractionConnections.size(); i++) {
            final RemoteAccessibilityConnection c = mGlobalInteractionConnections.valueAt(i);
            if (c != null && c.getUid() == uid && c.getRemote() != null) out.add(c);
        }
        if (isValidUserForInteractionConnectionsLocked(userId)) {
            final SparseArray<RemoteAccessibilityConnection> m =
                    getInteractionConnectionsForUserLocked(userId);
            for (int i = 0; i < m.size(); i++) {
                final RemoteAccessibilityConnection c = m.valueAt(i);
                if (c != null && c.getUid() == uid && c.getRemote() != null) out.add(c);
            }
        }
        return out;
    }

    public RemoteAccessibilityConnection getConnectionLocked(int userId, int windowId) {'''),
])

edit(AMS, [
 ('''    /** PCAF: interaction connection of a window, for live source-reference re-validation. */''',
  '''    /** PCAF: connections currently registered by an app uid, for live re-validation. */
    java.util.List<AccessibilityWindowManager.RemoteAccessibilityConnection> pcafConnectionsForUid(
            int uid) {
        synchronized (mLock) {
            return mA11yWindowManager.pcafConnectionsForUidLocked(mCurrentUserId, uid);
        }
    }

    /** PCAF: interaction connection of a window, for live source-reference re-validation. */'''),
])

edit(PROBE, [
 ('''    @Override
    public PcafSourceRefLedger.Probed fetch(int windowId, long sourceNodeId) {
        final long t0 = SystemClock.elapsedRealtimeNanos();
        final AccessibilityWindowManager.RemoteAccessibilityConnection c =
                mAms.pcafConnectionForWindow(windowId);
        if (c == null) {
            return new PcafSourceRefLedger.Probed(false, -1, null, null, micros(t0));
        }
        final int iid = IDS.incrementAndGet();''',
  '''    @Override
    public PcafSourceRefLedger.Probed fetch(int windowId, long sourceNodeId, int srcUid) {
        final long t0 = SystemClock.elapsedRealtimeNanos();
        // Candidates: the recorded window if it still belongs to the same app, then every other
        // window that app currently has registered (window ids change when accessibility toggles).
        final java.util.ArrayList<AccessibilityWindowManager.RemoteAccessibilityConnection> cands =
                new java.util.ArrayList<>();
        final AccessibilityWindowManager.RemoteAccessibilityConnection w =
                mAms.pcafConnectionForWindow(windowId);
        if (w != null && w.getUid() == srcUid) cands.add(w);
        for (AccessibilityWindowManager.RemoteAccessibilityConnection c :
                mAms.pcafConnectionsForUid(srcUid)) {
            if (!cands.contains(c)) cands.add(c);
        }
        if (cands.isEmpty()) {
            android.util.Slog.i("PcafSrcRef", "LIVE-PROBE uid=" + srcUid + " window=" + windowId
                    + " no registered connection");
            return null;
        }
        boolean anyReply = false;
        for (AccessibilityWindowManager.RemoteAccessibilityConnection c : cands) {
            final PcafSourceRefLedger.Probed p = fetchFrom(c, sourceNodeId, t0);
            if (p == null) continue;
            anyReply = true;
            if (p.found) {
                android.util.Slog.i("PcafSrcRef", "LIVE-PROBE uid=" + srcUid + " recordedWindow="
                        + windowId + " candidates=" + cands.size() + " found");
                return p;
            }
        }
        android.util.Slog.i("PcafSrcRef", "LIVE-PROBE uid=" + srcUid + " recordedWindow=" + windowId
                + " candidates=" + cands.size() + " node absent (anyReply=" + anyReply + ")");
        return anyReply ? new PcafSourceRefLedger.Probed(false, srcUid, null, null, micros(t0))
                : null;
    }

    /** One fetch through one connection; null = no reply in time. */
    private PcafSourceRefLedger.Probed fetchFrom(
            AccessibilityWindowManager.RemoteAccessibilityConnection c, long sourceNodeId,
            long t0) {
        final int iid = IDS.incrementAndGet();'''),
])
print('LIVE FIX 2 OK')
