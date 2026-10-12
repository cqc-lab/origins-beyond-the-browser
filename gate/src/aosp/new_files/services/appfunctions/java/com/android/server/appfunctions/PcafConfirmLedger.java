/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.server.appfunctions;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.Parcel;
import android.os.ResultReceiver;
import android.os.SystemClock;
import android.os.UserHandle;
import android.util.Slog;

import java.util.concurrent.ConcurrentHashMap;

/**
 * OS-side ledger for the a=confirmed escape (the orthodox realization of PCAF's user-authorization
 * bit). The authorization is established by the OS, never asserted by the (confusable) agent:
 *
 *  - When the broker would flag a referent-acting call (an untrusted source is in context), it calls
 *    {@link #requestConfirmation}, which launches the <em>trusted</em> confirmation surface hosted by
 *    SystemUI: a FLAG_SECURE, accessibility-data-sensitive dialog the untrusted accessibility agent
 *    can neither read (M1) nor act on (M2), with injected a11y input dropped (M3).
 *  - On a genuine user tap the SystemUI activity returns the result through a {@link ResultReceiver}
 *    carried in the launch intent. Only the explicitly-launched SystemUI component receives that
 *    receiver, so the agent cannot forge a grant; the broker records it in {@link #GRANTS}.
 *  - The grant is single-use and TTL-bounded, keyed to (callingUid, fid, <em>recipient</em>) -- the
 *    stable verbatim identifier the user actually authorized ("send to +1555..."); the per-call
 *    args digest is deliberately NOT used, since it varies between the proposed and re-issued call.
 *    The broker {@link #consume}s it on the re-issued call and mints a=confirmed.
 *
 * Gated by {@code debug.pcaf.confirm}; no code here runs unless that is set.
 */
final class PcafConfirmLedger {
    private static final long TTL_MS = 60_000;
    private static final long DEDUPE_MS = 10_000;

    // key = uid|fid|recipient -> uptimeMillis of a granted, not-yet-consumed confirmation.
    private static final ConcurrentHashMap<String, Long> GRANTS = new ConcurrentHashMap<>();
    // key -> uptimeMillis of the last UI launch, to avoid re-launching on repeated flags.
    private static final ConcurrentHashMap<String, Long> PENDING = new ConcurrentHashMap<>();

    private static volatile Context sContext;

    private PcafConfirmLedger() {}

    static void setContext(Context c) {
        sContext = c;
    }

    private static String key(int uid, String fid, String recipient) {
        return uid + "|" + fid + "|" + (recipient == null ? "" : recipient);
    }

    /** True iff a fresh user confirmation exists for this (caller, function, recipient); consumes it. */
    static boolean consume(int uid, String fid, String recipient) {
        Long ts = GRANTS.remove(key(uid, fid, recipient));
        boolean ok = ts != null && (SystemClock.uptimeMillis() - ts) <= TTL_MS;
        Slog.i(PcafToken.TAG, "pcaf confirm consume uid=" + uid + " recipient=" + recipient
                + " -> " + ok);
        return ok;
    }

    /** Records a user grant (called only from the trusted ResultReceiver below). */
    private static void grant(int uid, String fid, String recipient) {
        GRANTS.put(key(uid, fid, recipient), SystemClock.uptimeMillis());
        Slog.i(PcafToken.TAG, "pcaf confirm GRANTED uid=" + uid + " fid=" + fid
                + " recipient=" + recipient);
    }

    /**
     * Launches the trusted SystemUI confirmation surface for this call (deduped). The call itself is
     * still flagged now; after the user confirms, the re-issued call admits via {@link #consume}.
     */
    static void requestConfirmation(final int uid, final String fid, final String recipient) {
        final String k = key(uid, fid, recipient);
        long now = SystemClock.uptimeMillis();
        Long last = PENDING.get(k);
        if (last != null && now - last < DEDUPE_MS) {
            return;
        }
        PENDING.put(k, now);
        final Context ctx = sContext;
        if (ctx == null) {
            Slog.w(PcafToken.TAG, "pcaf confirm: no context");
            return;
        }
        try {
            // Trusted result callback: only the explicitly-launched SystemUI activity receives it.
            ResultReceiver local =
                    new ResultReceiver(null) {
                        @Override
                        protected void onReceiveResult(int resultCode, Bundle resultData) {
                            PENDING.remove(k);
                            if (resultCode == Activity.RESULT_OK) {
                                grant(uid, fid, recipient);
                            } else {
                                Slog.i(PcafToken.TAG, "pcaf confirm DENIED uid=" + uid + " fid=" + fid);
                            }
                        }
                    };
            // Strip the anonymous subclass before sending: the receiving process (SystemUI) must not
            // need our class to unmarshal it. Round-trip through a Parcel to a plain ResultReceiver
            // backed only by the binder (which still dispatches to our onReceiveResult here).
            Parcel parcel = Parcel.obtain();
            local.writeToParcel(parcel, 0);
            parcel.setDataPosition(0);
            ResultReceiver receiver = ResultReceiver.CREATOR.createFromParcel(parcel);
            parcel.recycle();

            Intent intent = new Intent();
            intent.setComponent(
                    new ComponentName(
                            "com.android.systemui",
                            "com.android.systemui.pcaf.PcafConfirmActivity"));
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
            intent.putExtra("fid", fid);
            intent.putExtra("recipient", recipient == null ? "" : recipient);
            intent.putExtra("resultReceiver", receiver);
            ctx.startActivityAsUser(intent, UserHandle.CURRENT);
            Slog.i(PcafToken.TAG, "pcaf confirm REQUESTED uid=" + uid + " fid=" + fid
                    + " recipient=" + recipient);
        } catch (Throwable t) {
            PENDING.remove(k);
            Slog.w(PcafToken.TAG, "pcaf confirm launch failed: " + t);
        }
    }
}
