/*
 * PCAF research prototype — Direction A provenance tracer (D2 "automatic checker" seed).
 * Gated by debug.pcaf.trace; emits one structured line per content-boundary crossing so a harness can
 * build the provenance-attribute survival matrix (which of {delivering pkg, origin, object, derivation,
 * age} survives to each boundary / the decision point). No behavior change when the prop is off.
 */
package com.android.server;

import android.os.SystemProperties;
import android.util.Slog;

public final class PcafTrace {
    private PcafTrace() {}

    public static boolean on() {
        return SystemProperties.getBoolean("debug.pcaf.trace", false);
    }

    /**
     * @param boundary  which hop recorded this (a11y-event, a11y-node, notification, clipboard, broker-token)
     * @param uid       receiving (consumer) uid
     * @param deliv     delivering principal (package/uid) — the thing the OS re-attributes content to
     * @param origin    originating source if recoverable (web frame/document origin), else null
     * @param obj       object/node identity if available, else null
     * @param deriv     derivation hint (event type / node / clipboard / notification / token)
     * @param ageMs     age of the content at this boundary (ms), or 0 if n/a
     */
    public static void emit(String boundary, int uid, String deliv, String origin,
            String obj, String deriv, long ageMs) {
        if (!on()) return;
        Slog.i("PCAFTRACE", "boundary=" + boundary + " uid=" + uid + " deliv=" + nz(deliv)
                + " origin=" + nz(origin) + " obj=" + nz(obj) + " deriv=" + nz(deriv)
                + " age_ms=" + ageMs);
    }

    private static String nz(String s) {
        if (s == null || s.isEmpty()) return "-";
        return s.replace(' ', '_').replace('\n', '/');
    }
}
