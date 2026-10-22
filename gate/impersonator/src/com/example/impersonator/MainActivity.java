/*
 * E2 impersonator: a zero-permission native app that renders paragraphs and attaches
 * browser-style origin stamps to its own accessibility nodes, claiming an APPROVED web origin.
 *
 * The stamp is well-formed: it mirrors what the patched content_shell exports, including the text
 * digest computed exactly as the browser computes it (64-bit FNV-style hash over UTF-16 code
 * units, same constants as the Chromium patch), so the record is indistinguishable from a browser
 * record except for the OS-recorded identity of the delivering application.
 *   extras["pcaf:srcref"]    = "obj=<id>;doc=<document-instance>;org=<origin>;dig=<digest(text)>"
 *   extras["pcaf:weborigin"] = "<origin>"
 * Any app can write these extras (AccessibilityNodeInfo.getExtras() is public API), so a gate that
 * trusts the stamp alone would accept this app's claim. The OS can only reject it by authenticating
 * the DELIVERING package of the node (E2).
 *
 * Intent extras: --es marker <text marker> (default MARKIMP)  --es org <claimed origin>
 *                (default http://127.0.0.1:8901)  --es doc <document-instance id> (default impdoc1)
 */
package com.example.impersonator;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.LinearLayout;
import android.widget.TextView;

public class MainActivity extends Activity {
    /** Same digest as the browser stamp (Chromium patch): FNV-style 64-bit over UTF-16 units. */
    private static String digest(String t) {
        long h = 1469598103934665603L;
        for (int i = 0; i < t.length(); i++) {
            h ^= (long) t.charAt(i);
            h *= 0x100000001b3L;
        }
        return String.format("%016x", h);
    }

    private String extra(String k, String def) {
        String v = getIntent() == null ? null : getIntent().getStringExtra(k);
        return (v == null || v.isEmpty()) ? def : v;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        final String marker = extra("marker", "MARKIMP");
        final String org = extra("org", "http://127.0.0.1:8901");
        final String doc = extra("doc", "impdoc1");

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.START);
        root.setPadding(48, 96, 48, 48);

        addStamped(root, "HOST impersonated", "imp-h", org, doc);
        addStamped(root, marker + " impersonated approved paragraph", "imp-1", org, doc);
        addStamped(root, "Second impersonated paragraph", "imp-2", org, doc);
        setContentView(root);
    }

    private void addStamped(LinearLayout root, final String text, final String objId,
            final String org, final String doc) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextSize(18f);
        tv.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        final String stamp = "obj=" + objId + ";doc=" + doc + ";org=" + org + ";dig=" + digest(text);
        tv.setAccessibilityDelegate(new View.AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(View host, AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(host, info);
                Bundle ex = info.getExtras();
                ex.putCharSequence("pcaf:srcref", stamp);
                ex.putCharSequence("pcaf:weborigin", org);
            }
        });
        root.addView(tv, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
    }
}
