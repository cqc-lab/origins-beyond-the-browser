/*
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
