/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.server.accessibility;

import android.os.RemoteException;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.IAccessibilityInteractionConnectionCallback;

import java.util.List;

/**
 * Wraps an accessibility node-fetch callback so system_server observes the node content (text) the
 * OS returns to an accessibility service, and records it per source package for the broker's
 * argument-to-source binding. Node content normally flows app-&gt;service directly; inserting this
 * wrapper (as the PiP action-replacing path does) lets the OS, not the agent, capture it. All
 * results are forwarded unchanged.
 */
final class PcafContentCapturingCallback extends IAccessibilityInteractionConnectionCallback.Stub {
    private final IAccessibilityInteractionConnectionCallback mInner;
    private final int mUid;
    // PCAF E2: OS-authenticated identity of the app delivering the fetched nodes (-1/null = unknown).
    private final int mSrcUid;
    private final String mSrcPkg;

    PcafContentCapturingCallback(IAccessibilityInteractionConnectionCallback inner, int uid) {
        this(inner, uid, -1, null);
    }

    PcafContentCapturingCallback(IAccessibilityInteractionConnectionCallback inner, int uid,
            int srcUid, String srcPkg) {
        mInner = inner;
        mUid = uid;
        mSrcUid = srcUid;
        mSrcPkg = srcPkg;
    }

    // PCAF_HANDLES_NODE_METHOD idea(3): try to replace high-entropy spans in the node text the
    // OS is about to hand the agent with opaque handles, so a node-reading agent never receives the
    // raw untrusted value. Gated by debug.pcaf.handles. Logs whether the returned node is mutable
    // (setText succeeds) or sealed/immutable (setText throws) -- the structural obstacle to OS-level
    // data-control separation on the node-fetch path.
    private void maybeSubstitute(AccessibilityNodeInfo n) {
        if (n == null) return;
        try {
            if (!android.os.SystemProperties.getBoolean("debug.pcaf.handles", false)) return;
            CharSequence pkgCs = n.getPackageName();
            if (pkgCs == null) return;
            String src = pkgCs.toString();
            if (com.android.server.PcafHandleLedger.isTrustedSource(src)) return;
            CharSequence t = n.getText();
            if (t == null || t.length() == 0) return;
            String orig = t.toString();
            String sub = com.android.server.PcafHandleLedger.substitute(mUid, src, orig);
            if (!sub.equals(orig)) {
                try {
                    n.setText(sub);
                    android.util.Slog.i("PcafHandles",
                            "node-fetch substituted agent-facing text src=" + src + " '" + orig
                                    + "' -> '" + sub + "'");
                } catch (Throwable setEx) {
                    android.util.Slog.w("PcafHandles",
                            "node-fetch setText BLOCKED (sealed/immutable node) src=" + src
                                    + " value='" + orig + "' ex=" + setEx);
                }
            }
        } catch (Throwable e) {
            // best effort; never break node fetch
        }
    }

    private void capture(AccessibilityNodeInfo n) {
        if (n == null) {
            return;
        }
        try {
            if (android.os.SystemProperties.getBoolean("debug.pcaf.extras", false)) {
                android.os.Bundle pcafExAll = n.getExtras();
                StringBuilder pcafKb = new StringBuilder();
                if (pcafExAll != null) {
                    for (String pcafK : pcafExAll.keySet()) {
                        Object pcafV = pcafExAll.get(pcafK);
                        String pcafVs = pcafV == null ? "null" : pcafV.toString();
                        if (pcafVs.length() > 80) pcafVs = pcafVs.substring(0, 80);
                        pcafKb.append(pcafK).append('=').append(pcafVs).append(" || ");
                    }
                }
                CharSequence pcafTt = n.getText();
                String pcafTs = pcafTt == null ? "-" : pcafTt.toString();
                if (pcafTs.length() > 44) pcafTs = pcafTs.substring(0, 44);
                java.util.List<String> pcafAvail = null;
                try { pcafAvail = n.getAvailableExtraData(); } catch (Throwable pcafAvIg) {}
                android.util.Slog.i("PCAFEXTRAS", "pkg=" + n.getPackageName()
                        + " cls=" + n.getClassName() + " rid=" + n.getViewIdResourceName()
                        + " text=" + pcafTs
                        + " extras{" + pcafKb + "} availExtraData=" + pcafAvail);
            }
        } catch (Throwable pcafExIg) {}
        try {
            CharSequence pkgCs = n.getPackageName();
            if (pkgCs == null) {
                return;
            }
            String src = pkgCs.toString();
            // PCAF fine-grained web-origin: this fetched node may carry the per-FRAME web document
            // origin that the patched WebView/content a11y stamped into extras ("pcaf:weborigin").
            // If present, record the source as the web ORIGIN (observed by the OS below the agent on
            // the node-fetch path), not just the host package. Gated by debug.pcaf.web_stamp.
            try {
                if (android.os.SystemProperties.getBoolean("debug.pcaf.web_stamp", false)) {
                    android.os.Bundle ex = n.getExtras();
                    if (ex != null) {
                        CharSequence o = ex.getCharSequence("pcaf:weborigin");
                        if (o != null && o.length() > 0) {
                            src = "web@" + o.toString();
                            android.util.Slog.i("PcafProvenance",
                                    "node-fetch web-origin: " + src);
                        }
                    }
                }
            } catch (Throwable t2) {
                // best effort
            }
            // PCAF Phase B: capture the browser-stamped source-reference tuple (pcaf:srcref) and
            // feed the OS source-ref ledger; a pending trusted selection commits a reference here.
            try {
                if (android.os.SystemProperties.getBoolean("debug.pcaf.srcref", false)) {
                    android.os.Bundle sx = n.getExtras();
                    if (sx != null) {
                        CharSequence sref = sx.getCharSequence("pcaf:srcref");
                        if (sref != null && sref.length() > 0) {
                            CharSequence stx = n.getText();
                            com.android.server.PcafSourceRefLedger.observe(mUid, sref.toString(),
                                    stx == null ? "" : stx.toString(), mSrcUid, mSrcPkg,
                                    n.getWindowId(), n.getSourceNodeId());
                            com.android.server.PcafSourceRefLedger.maybeDecideFromProps(mUid);
                        }
                    }
                }
            } catch (Throwable sdt) {
                // best effort
            }
            StringBuilder sb = new StringBuilder();
            CharSequence t = n.getText();
            if (t != null) {
                sb.append(t).append(' ');
            }
            CharSequence d = n.getContentDescription();
            if (d != null) {
                sb.append(d);
            }
            if (sb.length() > 0) {
                String pcafTraceOrigin = null;
                try {
                    android.os.Bundle pcafEx = n.getExtras();
                    if (pcafEx != null) {
                        CharSequence pcafO = pcafEx.getCharSequence("pcaf:weborigin");
                        if (pcafO != null) pcafTraceOrigin = pcafO.toString();
                    }
                } catch (Throwable ignore) {}
                // PCAFTRACE_NODE
                com.android.server.PcafTrace.emit("a11y-node", mUid,
                        pkgCs == null ? null : pkgCs.toString(), pcafTraceOrigin,
                        null, "node", 0L);
                PcafProvenanceLog.SHARED.record(
                        mUid, src, sb.toString(), SystemClock.uptimeMillis());
            }
        } catch (Throwable e) {
            // best effort
        }
    }

    @Override
    public void setFindAccessibilityNodeInfoResult(AccessibilityNodeInfo info, int interactionId)
            throws RemoteException {
        capture(info);
        maybeSubstitute(info); // PCAF_HANDLES_NODE_SINGLE
        mInner.setFindAccessibilityNodeInfoResult(info, interactionId);
    }

    @Override
    public void setFindAccessibilityNodeInfosResult(
            List<AccessibilityNodeInfo> infos, int interactionId) throws RemoteException {
        if (infos != null) {
            for (AccessibilityNodeInfo n : infos) {
                capture(n);
                maybeSubstitute(n); // PCAF_HANDLES_NODE_LIST
            }
        }
        mInner.setFindAccessibilityNodeInfosResult(infos, interactionId);
    }

    @Override
    public void setPrefetchAccessibilityNodeInfoResult(
            List<AccessibilityNodeInfo> infos, int interactionId) throws RemoteException {
        if (infos != null) {
            for (AccessibilityNodeInfo n : infos) {
                capture(n);
                maybeSubstitute(n); // PCAF_HANDLES_NODE_PREFETCH
            }
        }
        mInner.setPrefetchAccessibilityNodeInfoResult(infos, interactionId);
    }

    @Override
    public void setPerformAccessibilityActionResult(boolean succeeded, int interactionId)
            throws RemoteException {
        mInner.setPerformAccessibilityActionResult(succeeded, interactionId);
    }

    @Override
    public void sendTakeScreenshotOfWindowError(int errorCode, int interactionId)
            throws RemoteException {
        mInner.sendTakeScreenshotOfWindowError(errorCode, interactionId);
    }

    @Override
    public void sendAttachOverlayResult(int result, int interactionId) throws RemoteException {
        mInner.sendAttachOverlayResult(result, interactionId);
    }
}
