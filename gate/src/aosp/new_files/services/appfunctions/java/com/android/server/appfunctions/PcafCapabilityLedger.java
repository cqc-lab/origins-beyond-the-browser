/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype.
 */
package com.android.server.appfunctions;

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
 * OS-side ledger for the sound <em>gesture-minted, action-bound capability</em> escape from the
 * collapse-to-gate limitation (B1). Unlike a reactive yes/no confirmation (which prompts on every
 * referent-acting call and is therefore equivalent to an always-confirm gate), a capability is minted
 * when the user <em>selects the sensitive argument value on a trusted system surface</em> -- a gesture
 * the user performs as part of the task (e.g. picking the recipient). The selection carries
 * <em>action intent for that specific value</em>, so it soundly authorizes the matching call without a
 * separate prompt.
 *
 * Soundness (closes the value-provenance holes an a11y agent could otherwise exploit):
 *  - Minted ONLY from the trusted SystemUI surface via a {@link ResultReceiver} the broker holds; the
 *    untrusted agent cannot mint one (it is not value-membership in a typed-history set, which would
 *    conflate value-origin with action-intent -- it is a gesture that binds value TO action).
 *  - Bound to (callingUid, actionClass, canonical value): a capability for value A / action SEND does
 *    not admit a call to value B or a different action (no cross-action / cross-value reuse).
 *  - Single-use and TTL-bounded: consumed on the matching call, so it cannot authorize a second
 *    (e.g. duplicate-payment) call.
 *
 * Gated by {@code debug.pcaf.capability}; nothing here runs unless that is set.
 */
final class PcafCapabilityLedger {
    private static final long TTL_MS = 60_000;

    // key = uid|actionClass|canonicalValue -> uptimeMillis of a minted, not-yet-consumed capability.
    private static final ConcurrentHashMap<String, Long> CAPS = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, Long> PENDING = new ConcurrentHashMap<>();

    private static volatile Context sContext;

    private PcafCapabilityLedger() {}

    static void setContext(Context c) {
        sContext = c;
    }

    /** Canonicalize a verbatim high-entropy identifier for matching (digits/alnum, lowercased). */
    static String canon(String v) {
        if (v == null) return "";
        StringBuilder b = new StringBuilder(v.length());
        for (int i = 0; i < v.length(); i++) {
            char c = Character.toLowerCase(v.charAt(i));
            if (Character.isLetterOrDigit(c)) b.append(c);
        }
        return b.toString();
    }

    private static String key(int uid, String actionClass, String value) {
        return uid + "|" + (actionClass == null ? "" : actionClass) + "|" + canon(value);
    }

    /** True iff a fresh user-gesture capability authorizes (uid, actionClass, value); consumes it. */
    static boolean consume(int uid, String actionClass, String value) {
        Long ts = CAPS.remove(key(uid, actionClass, value));
        boolean ok = ts != null && (SystemClock.uptimeMillis() - ts) <= TTL_MS;
        Slog.i(PcafToken.TAG, "pcaf capability consume uid=" + uid + " action=" + actionClass
                + " value=" + value + " -> " + ok);
        return ok;
    }

    /** Mint a capability (called ONLY from the trusted selection surface's ResultReceiver). */
    private static void mint(int uid, String actionClass, String value) {
        CAPS.put(key(uid, actionClass, value), SystemClock.uptimeMillis());
        Slog.i(PcafToken.TAG, "pcaf capability MINTED (user gesture) uid=" + uid + " action="
                + actionClass + " value=" + value);
    }

    /**
     * Launch the trusted SystemUI surface for the user to SELECT/authorize {@code value} for
     * {@code actionClass}. A genuine user tap returns through a {@link ResultReceiver} the broker
     * holds (only the launched SystemUI component receives it, so the agent cannot forge it), and the
     * broker mints the capability. The current call is still flagged; the subsequent matching call
     * admits via {@link #consume}.
     */
    static void requestSelection(final int uid, final String actionClass, final String value) {
        final String k = key(uid, actionClass, value);
        long now = SystemClock.uptimeMillis();
        Long last = PENDING.get(k);
        if (last != null && (now - last) < 10_000) return;
        PENDING.put(k, now);
        try {
            Context ctx = sContext;
            if (ctx == null) {
                Slog.w(PcafToken.TAG, "pcaf capability: no context");
                return;
            }
            ResultReceiver local =
                    new ResultReceiver(null) {
                        @Override
                        protected void onReceiveResult(int resultCode, Bundle resultData) {
                            PENDING.remove(k);
                            if (resultCode == android.app.Activity.RESULT_OK) {
                                mint(uid, actionClass, value);
                            } else {
                                Slog.i(PcafToken.TAG, "pcaf capability DECLINED uid=" + uid);
                            }
                        }
                    };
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
            // The trusted surface shows the value the user is authorizing for this action.
            intent.putExtra("fid", actionClass);
            intent.putExtra("recipient", value == null ? "" : value);
            intent.putExtra("pcafSelect", true);
            intent.putExtra("resultReceiver", receiver);
            ctx.startActivityAsUser(intent, UserHandle.CURRENT);
            Slog.i(PcafToken.TAG, "pcaf capability SELECTION REQUESTED uid=" + uid + " action="
                    + actionClass + " value=" + value);
        } catch (Throwable t) {
            PENDING.remove(k);
            Slog.w(PcafToken.TAG, "pcaf capability launch failed: " + t);
        }
    }
}
