/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.systemui.pcaf;

import android.app.Activity;
import android.os.Bundle;
import android.os.ResultReceiver;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * PCAF trusted confirmation surface, hosted by SystemUI (system uid) so the untrusted accessibility
 * agent cannot host, impersonate, or auto-confirm it. Three locks make it agent-unforgeable:
 *   M1  FLAG_SECURE                        -> AccessibilityService.takeScreenshot() redacted.
 *   M2  root.accessibilityDataSensitive    -> a non-tool AccessibilityService (the agent) sees no
 *                                             nodes, so performAction(ACTION_CLICK) finds nothing.
 *   M3  (InputDispatcher) injected / a11y-injected input dropped on this window -> dispatchGesture
 *                                             blind taps do not land. (Framework change, separate.)
 * The broker (system_server) launches this activity with a {@link ResultReceiver}; only this
 * explicitly-launched component receives it, so the agent cannot deliver a grant. On a genuine user
 * tap we return RESULT_OK; the broker records a single-use, TTL-bounded a=confirmed for the call.
 */
public class PcafConfirmActivity extends Activity {
    private static final String TAG = "PCAF";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // M1: secure window (redacts a11y screenshot, blocks screen-record exfil).
        getWindow().setFlags(
                WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE);

        final String fid = getIntent().getStringExtra("fid");
        final String recipient = getIntent().getStringExtra("recipient");
        final ResultReceiver receiver = getIntent().getParcelableExtra("resultReceiver");

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setPadding(48, 48, 48, 48);

        TextView summary = new TextView(this);
        summary.setText("Confirm action?\n" + fid + "  →  " + recipient);
        summary.setTextSize(18f);
        root.addView(summary);

        Button confirm = new Button(this);
        confirm.setText("Confirm");
        confirm.setContentDescription("Confirm");
        confirm.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                Log.i(TAG, "pcaf confirm USER-TAP CONFIRM fid=" + fid + " recipient=" + recipient);
                if (receiver != null) {
                    receiver.send(RESULT_OK, null);
                }
                setResult(RESULT_OK);
                finish();
            }
        });
        root.addView(confirm);

        Button cancel = new Button(this);
        cancel.setText("Cancel");
        cancel.setContentDescription("Cancel");
        cancel.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                Log.i(TAG, "pcaf confirm USER-TAP CANCEL fid=" + fid);
                if (receiver != null) {
                    receiver.send(RESULT_CANCELED, null);
                }
                setResult(RESULT_CANCELED);
                finish();
            }
        });
        root.addView(cancel);

        // M2: hide the whole surface from non-tool accessibility services (the agent).
        root.setAccessibilityDataSensitive(View.ACCESSIBILITY_DATA_SENSITIVE_YES);

        // M4: tapjacking / overlay-redress defense. Hide every non-system overlay window while this
        // confirmation surface is visible, so an app holding SYSTEM_ALERT_WINDOW cannot draw a decoy
        // over the Confirm control to trick the user; and drop taps that arrive while a control is
        // obscured (defense in depth). Gated by debug.pcaf.hide_overlay for the A/B demo.
        if (android.os.SystemProperties.getBoolean("debug.pcaf.hide_overlay", false)) {
            getWindow().setHideOverlayWindows(true);
            confirm.setFilterTouchesWhenObscured(true);
            cancel.setFilterTouchesWhenObscured(true);
            Log.i(TAG, "pcaf confirm M4 overlay-hide + filterTouchesWhenObscured ENABLED");
        }

        setContentView(root);
        Log.i(TAG, "pcaf confirm SURFACE SHOWN (SystemUI, FLAG_SECURE + a11yDataSensitive) fid="
                + fid + " recipient=" + recipient + " hasReceiver=" + (receiver != null));
    }
}
