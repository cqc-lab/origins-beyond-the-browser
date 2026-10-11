/*
 * Minimal, standalone AccessibilityService that uses ONLY public accessibility APIs
 * (getRootInActiveWindow, AccessibilityNodeInfo.getExtras / getAvailableExtraData) to dump the
 * per-node metadata an accessibility consumer actually receives. No framework modification is
 * involved. Used to independently confirm whether the stock WebView exposes a per-node document
 * security origin for web content. Logs under tag "A11YDUMP".
 */
package com.example.a11ydump;

import android.accessibilityservice.AccessibilityService;
import android.os.Bundle;
import android.util.Log;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;

import java.util.List;

public class WebOriginDumpService extends AccessibilityService {
    private static final String TAG = "A11YDUMP";
    private long mLastDump = 0;

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        if (event == null) return;
        int t = event.getEventType();
        if (t != AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED
                && t != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return;
        long now = System.currentTimeMillis();
        if (now - mLastDump < 1500) return;  // throttle
        mLastDump = now;
        AccessibilityNodeInfo root = getRootInActiveWindow();
        if (root == null) return;
        try {
            walk(root, 0);
        } catch (Throwable e) {
            Log.w(TAG, "walk error: " + e);
        }
    }

    private void walk(AccessibilityNodeInfo n, int depth) {
        if (n == null || depth > 50) return;
        try {
            CharSequence pkgCs = n.getPackageName();
            String pkg = pkgCs == null ? "-" : pkgCs.toString();
            if (pkg.contains("webview_shell")) {
                Bundle ex = n.getExtras();
                StringBuilder kb = new StringBuilder();
                if (ex != null) {
                    for (String k : ex.keySet()) {
                        Object v = ex.get(k);
                        String vs = v == null ? "null" : v.toString();
                        if (vs.length() > 80) vs = vs.substring(0, 80);
                        kb.append(k).append('=').append(vs).append(" | ");
                    }
                }
                List<String> avail = n.getAvailableExtraData();
                CharSequence tx = n.getText();
                String ts = tx == null ? "-" : tx.toString();
                if (ts.length() > 48) ts = ts.substring(0, 48);
                Log.i(TAG, "pkg=" + pkg + " cls=" + n.getClassName()
                        + " rid=" + n.getViewIdResourceName() + " text=" + ts
                        + " extras{" + kb + "} availExtraData=" + avail);
            }
            int c = n.getChildCount();
            for (int i = 0; i < c; i++) {
                walk(n.getChild(i), depth + 1);
            }
        } catch (Throwable e) {
            // best effort; never crash the dump
        }
    }

    @Override
    public void onInterrupt() {}
}
