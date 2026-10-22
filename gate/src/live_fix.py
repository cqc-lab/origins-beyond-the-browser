#!/usr/bin/env python3
# Live-reference re-validation at decision time (replaces the two-second observation-gap heuristic).
#
# At decision time the OS fetches the referenced node again through the interaction connection of
# the window that delivered it (the same channel accessibility services use, opened by
# system_server itself, not by the agent) and reads the browser's current stamp:
#   node absent / window gone / connection dead          -> stale-gone
#   window now delivered by a different app               -> stale-gone
#   different document instance, or document not active  -> stale-navigated
#   (back/forward cache or pending deletion: act=0)
#   same document, different text digest                  -> stale-changed
#   no recorded location, no probe, or no reply in time   -> stale-unverified (fail closed)
#   otherwise                                             -> admit (the approved snapshot is sent)
# Immutable references are unchanged: the approved snapshot survives navigation and in-place edits.
import os
A = os.path.expanduser('~/aosp/frameworks/base/services')
LEDGER = A + '/core/java/com/android/server/PcafSourceRefLedger.java'
CAPT = A + '/accessibility/java/com/android/server/accessibility/PcafContentCapturingCallback.java'
AMS = A + '/accessibility/java/com/android/server/accessibility/AccessibilityManagerService.java'
PROBE = A + '/accessibility/java/com/android/server/accessibility/PcafLiveProbe.java'

def edit(path, pairs):
    s = open(path, encoding='utf-8').read()
    for a, b in pairs:
        assert s.count(a) == 1, (path, a[:70], s.count(a))
        s = s.replace(a, b)
    open(path, 'w', encoding='utf-8').write(s)

# ---------------------------------------------------------------- ledger
edit(LEDGER, [
 ('''    // document-instance presence: tree_id -> last observed time; a live ref stays valid only
    // while its bound document-instance is still seen in the current accessibility tree.
    private static final ConcurrentHashMap<String, Long> CURRENT_DOCS = new ConcurrentHashMap<>();
    private static volatile long LAST_OBSERVE = 0L;
    private static final long LIVE_GRACE_MS = 2000L;
''',
  '''    // ---------------- live-reference re-validation at decision time ----------------
    /** The referenced node as fetched again from the window that delivered it. */
    public static final class Probed {
        public final boolean found; public final int srcUid; public final String srcPkg, srcref;
        public final long micros;
        public Probed(boolean found, int srcUid, String srcPkg, String srcref, long micros) {
            this.found = found; this.srcUid = srcUid; this.srcPkg = srcPkg; this.srcref = srcref;
            this.micros = micros;
        }
    }
    /** Implemented by the accessibility manager: fetch one node through a window's connection. */
    public interface LiveProbe {
        /** null = no reply in time (unverified); found=false = node or window no longer exists. */
        Probed fetch(int windowId, long sourceNodeId);
    }
    private static volatile LiveProbe LIVE_PROBE;
    public static void setLiveProbe(LiveProbe p) { LIVE_PROBE = p; }
    /** uid|obj -> "windowId|sourceNodeId" of the latest observation; refId -> the same at mint. */
    private static final ConcurrentHashMap<String, String> OBJ_LOC = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, String> REF_LOC = new ConcurrentHashMap<>();
'''),
 ('''        OBSERVED.put(uid + "|" + obj, new Obs(doc, org, dig, text, now));
        if (!doc.isEmpty()) { CURRENT_DOCS.put(doc, now); LAST_OBSERVE = now; }
''',
  '''        OBSERVED.put(uid + "|" + obj, new Obs(doc, org, dig, text, now));
'''),
 ('''                REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + p.obj, "-|-1|-|0"));''',
  '''                REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + p.obj, "-|-1|-|0"));
                REF_LOC.put(refId, OBJ_LOC.getOrDefault(uid + "|" + p.obj, ""));'''),
 ('''        REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + obj, "-|-1|-|0"));''',
  '''        REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + obj, "-|-1|-|0"));
        REF_LOC.put(refId, OBJ_LOC.getOrDefault(uid + "|" + obj, ""));'''),
 ('''    /** OS a11y delivery records the stamp together with the delivering app authenticated identity. */
    public static void observe(int uid, String srcref, String text, int srcUid, String srcPkg) {''',
  '''    /** As below, also recording where the node lives (window, accessibility node id) so a live
     *  reference can be re-validated against the browser at decision time. */
    public static void observe(int uid, String srcref, String text, int srcUid, String srcPkg,
                               int windowId, long sourceNodeId) {
        if (!SystemProperties.getBoolean("debug.pcaf.srcref", false)) return;
        if (srcref == null || srcref.isEmpty()) return;
        String o = parse(srcref)[0];
        if (!o.isEmpty() && windowId >= 0) OBJ_LOC.put(uid + "|" + o, windowId + "|" + sourceNodeId);
        observe(uid, srcref, text, srcUid, srcPkg);
    }

    /** One field of a stamp ("" if absent). */
    public static String field(String ref, String key) {
        if (ref == null) return "";
        for (String kv : ref.split(";")) {
            int e = kv.indexOf('=');
            if (e > 0 && kv.substring(0, e).equals(key)) return kv.substring(e + 1);
        }
        return "";
    }

    private static int recordedSrcUid(String refId) {
        String s = REF_SRC.get(refId);
        if (s == null) return -1;
        String[] p = s.split("\\\\|", -1);
        try { return p.length > 1 ? Integer.parseInt(p[1]) : -1; } catch (NumberFormatException e) { return -1; }
    }

    /** OS a11y delivery records the stamp together with the delivering app authenticated identity. */
    public static void observe(int uid, String srcref, String text, int srcUid, String srcPkg) {'''),
 ('''            // lifetime: a live reference must still denote the same document-instance and origin.
            if (r.live) {
                Long seen = CURRENT_DOCS.get(r.doc);
                Slog.i(TAG, "LIVE-CHK refDoc=" + r.doc + " seen=" + seen + " lastObserve="
                        + LAST_OBSERVE + " diff=" + (seen == null ? -1 : (LAST_OBSERVE - seen))
                        + " ndocs=" + CURRENT_DOCS.size());
                if (seen == null) code = "stale-gone";
                else if (LAST_OBSERVE - seen > LIVE_GRACE_MS) code = "stale-navigated";
                else { code = "admit"; transmit = r.dig; }
            } else {''',
  '''            // lifetime: a live reference is re-validated now, against the browser's current
            // stamp for the same node, fetched by the OS through the delivering window.
            if (r.live) {
                String loc = REF_LOC.getOrDefault(r.refId, "");
                int winId = -1; long nodeId = -1;
                try {
                    String[] lp = loc.split("\\\\|");
                    winId = Integer.parseInt(lp[0]); nodeId = Long.parseLong(lp[1]);
                } catch (Throwable ignore) { }
                LiveProbe probe = LIVE_PROBE;
                Probed pr = (probe == null || winId < 0) ? null : probe.fetch(winId, nodeId);
                String why;
                if (pr == null) {
                    code = "stale-unverified";
                    why = probe == null ? "no probe" : (winId < 0 ? "no location" : "no reply");
                } else if (!pr.found) {
                    code = "stale-gone"; why = "node or window absent";
                } else if (pr.srcUid != recordedSrcUid(r.refId)) {
                    code = "stale-gone"; why = "window now delivered by uid " + pr.srcUid;
                } else {
                    String cDoc = field(pr.srcref, "doc"), cOrg = field(pr.srcref, "org");
                    String cDig = field(pr.srcref, "dig"), cAct = field(pr.srcref, "act");
                    if (!r.doc.equals(cDoc) || !"1".equals(cAct)
                            || !canonOrigin(r.org).equals(canonOrigin(cOrg))) {
                        code = "stale-navigated";
                    } else if (!r.dig.equals(cDig)) {
                        code = "stale-changed";
                    } else {
                        code = "admit"; transmit = r.dig;
                    }
                    why = "current(doc=" + cDoc + ",act=" + cAct + ",org=" + canonOrigin(cOrg)
                            + ",dig=" + cDig + ")";
                }
                Slog.i(TAG, "LIVE-CHK ref=" + r.refId + " refDoc=" + r.doc + " refDig=" + r.dig
                        + " loc=" + loc + " probeMicros=" + (pr == null ? -1 : pr.micros)
                        + " -> " + code + " " + why);
            } else {'''),
])

# ---------------------------------------------------------------- capture callback
edit(CAPT, [
 ('''                            com.android.server.PcafSourceRefLedger.observe(mUid, sref.toString(),
                                    stx == null ? "" : stx.toString(), mSrcUid, mSrcPkg);''',
  '''                            com.android.server.PcafSourceRefLedger.observe(mUid, sref.toString(),
                                    stx == null ? "" : stx.toString(), mSrcUid, mSrcPkg,
                                    n.getWindowId(), n.getSourceNodeId());'''),
])

# ---------------------------------------------------------------- accessibility manager
edit(AMS, [
 ('''    public AccessibilityManagerService(Context context) {
        super(PermissionEnforcer.fromContext(context));
        mContext = context;''',
  '''    public AccessibilityManagerService(Context context) {
        super(PermissionEnforcer.fromContext(context));
        mContext = context;
        // PCAF: live source references are re-validated by fetching their node again (decision time).
        com.android.server.PcafSourceRefLedger.setLiveProbe(new PcafLiveProbe(this));'''),
 ('''    @Override
    public int getCurrentUserIdLocked() {
        return mCurrentUserId;''',
  '''    /** PCAF: interaction connection of a window, for live source-reference re-validation. */
    AccessibilityWindowManager.RemoteAccessibilityConnection pcafConnectionForWindow(int windowId) {
        synchronized (mLock) {
            return mA11yWindowManager.getConnectionLocked(mCurrentUserId, windowId);
        }
    }

    @Override
    public int getCurrentUserIdLocked() {
        return mCurrentUserId;'''),
])

# ---------------------------------------------------------------- probe
open(PROBE, 'w', encoding='utf-8').write('''/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.server.accessibility;

import android.os.Binder;
import android.os.Bundle;
import android.os.Process;
import android.os.RemoteException;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.IAccessibilityInteractionConnectionCallback;

import com.android.server.PcafSourceRefLedger;

import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Re-validates a live source reference at decision time: system_server fetches the referenced node
 * again through the interaction connection of the window that delivered it (the channel
 * accessibility services use; here opened by the OS, not by the agent) and returns the browser's
 * current stamp for that node. The connection's uid is the OS-recorded identity of the app that now
 * owns the window. No reply within the timeout is reported as unverified (the ledger fails closed).
 */
final class PcafLiveProbe implements PcafSourceRefLedger.LiveProbe {
    private static final long TIMEOUT_MS = 1500;
    private static final float[] IDENTITY = {1f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 1f};
    private static final AtomicInteger IDS = new AtomicInteger(0x50CA0000);
    private final AccessibilityManagerService mAms;

    PcafLiveProbe(AccessibilityManagerService ams) {
        mAms = ams;
    }

    @Override
    public PcafSourceRefLedger.Probed fetch(int windowId, long sourceNodeId) {
        final long t0 = SystemClock.elapsedRealtimeNanos();
        final AccessibilityWindowManager.RemoteAccessibilityConnection c =
                mAms.pcafConnectionForWindow(windowId);
        if (c == null) {
            return new PcafSourceRefLedger.Probed(false, -1, null, null, micros(t0));
        }
        final int iid = IDS.incrementAndGet();
        final CountDownLatch latch = new CountDownLatch(1);
        final AccessibilityNodeInfo[] out = new AccessibilityNodeInfo[1];
        final IAccessibilityInteractionConnectionCallback cb =
                new IAccessibilityInteractionConnectionCallback.Stub() {
            @Override
            public void setFindAccessibilityNodeInfoResult(AccessibilityNodeInfo info, int id) {
                if (id == iid) { out[0] = info; latch.countDown(); }
            }
            @Override
            public void setFindAccessibilityNodeInfosResult(List<AccessibilityNodeInfo> infos,
                    int id) {
                if (id == iid) {
                    out[0] = (infos == null || infos.isEmpty()) ? null : infos.get(0);
                    latch.countDown();
                }
            }
            @Override
            public void setPrefetchAccessibilityNodeInfoResult(List<AccessibilityNodeInfo> infos,
                    int id) { }
            @Override
            public void setPerformAccessibilityActionResult(boolean succeeded, int id) { }
            @Override
            public void sendTakeScreenshotOfWindowError(int errorCode, int id) { }
            @Override
            public void sendAttachOverlayResult(int result, int id) { }
        };
        final long token = Binder.clearCallingIdentity();
        try {
            c.getRemote().findAccessibilityNodeInfoByAccessibilityId(sourceNodeId, null, iid, cb,
                    0, Process.myPid(), Thread.currentThread().getId(), null, IDENTITY, null);
        } catch (RemoteException e) {
            // The delivering process is gone: its documents no longer exist.
            return new PcafSourceRefLedger.Probed(false, c.getUid(), c.getPackageName(), null,
                    micros(t0));
        } finally {
            Binder.restoreCallingIdentity(token);
        }
        try {
            if (!latch.await(TIMEOUT_MS, TimeUnit.MILLISECONDS)) {
                return null;
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return null;
        }
        final AccessibilityNodeInfo n = out[0];
        if (n == null) {
            return new PcafSourceRefLedger.Probed(false, c.getUid(), c.getPackageName(), null,
                    micros(t0));
        }
        final Bundle ex = n.getExtras();
        final CharSequence s = ex == null ? null : ex.getCharSequence("pcaf:srcref");
        return new PcafSourceRefLedger.Probed(true, c.getUid(), c.getPackageName(),
                s == null ? "" : s.toString(), micros(t0));
    }

    private static long micros(long t0) {
        return (SystemClock.elapsedRealtimeNanos() - t0) / 1000;
    }
}
''')
print('LIVE FIX OK')
