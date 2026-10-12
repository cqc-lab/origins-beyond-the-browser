/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype -- idea (3):
 * capability-typed context / OS-enforced data-control separation.
 *
 * Problem this closes: the argument-binding refinement (debug.pcaf.bind) matches the call's
 * sensitive value against observed untrusted content. It is NOT sound: the agent sees the raw
 * untrusted value and can re-encode/transform it (e.g. "+1 555 000" -> "+15550...", base64, a
 * paraphrase) so the verbatim match fails and the call is admitted.
 *
 * Structural fix: the OS never hands the agent the raw untrusted value. At accessibility ingestion
 * (event delivery), high-entropy spans in UNTRUSTED content are replaced by opaque HANDLES
 * ("pcaf-hN"). The agent can therefore only emit the handle as an argument -- it cannot reproduce
 * or transform a value it never received. At the broker, a call that carries a handle is an
 * un-unwrapped untrusted value: it is admitted only if the user minted a gesture capability for the
 * UNDERLYING value on a trusted surface (the OS then unwraps handle -> value for the provider).
 *
 * In-memory, TTL-bounded, gated by debug.pcaf.handles; nothing here runs unless that is set.
 */
package com.android.server;

import android.os.SystemClock;
import android.util.Slog;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public final class PcafHandleLedger {
    private static final String TAG = "PcafHandles";
    private static final long TTL_MS = 120_000;
    private static final String PFX = "pcaf-h";
    // token run of identifier-like characters (emails, phones, ibans, ids, amounts)
    private static final Pattern TOKEN = Pattern.compile("[A-Za-z0-9][A-Za-z0-9@._+\\-]*");

    private static final AtomicInteger SEQ = new AtomicInteger();

    private static final class Entry {
        final String raw;
        final String src;
        final int uid;
        final long ts;
        Entry(String raw, String src, int uid, long ts) {
            this.raw = raw; this.src = src; this.uid = uid; this.ts = ts;
        }
    }

    private static final ConcurrentHashMap<String, Entry> BY_HANDLE = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, String> BY_KEY = new ConcurrentHashMap<>(); // uid|canon -> handle

    private PcafHandleLedger() {}

    /** Canonical form used only to give the SAME untrusted value a stable handle within the TTL. */
    static String canon(String v) {
        if (v == null) return "";
        StringBuilder b = new StringBuilder(v.length());
        for (int i = 0; i < v.length(); i++) {
            char c = Character.toLowerCase(v.charAt(i));
            if (Character.isLetterOrDigit(c)) b.append(c);
        }
        return b.toString();
    }

    /** A token worth hiding: carries identifying content (an '@', a digit, or >=8 alnum chars). */
    private static boolean highEntropy(String tok) {
        if (tok == null || tok.length() < 4) return false;
        if (tok.indexOf('@') >= 0) return true;
        int alnum = 0;
        boolean digit = false;
        for (int i = 0; i < tok.length(); i++) {
            char c = tok.charAt(i);
            if (Character.isDigit(c)) { digit = true; alnum++; }
            else if (Character.isLetterOrDigit(c)) alnum++;
        }
        return digit || alnum >= 8;
    }

    /** First-party/system content is trusted and not handle-substituted. */
    public static boolean isTrustedSource(String pkg) {
        if (pkg == null || pkg.isEmpty()) return true;
        return pkg.equals("android")
                || pkg.startsWith("com.android.")
                || pkg.startsWith("com.google.android.")
                || pkg.startsWith("web@com.android.");
    }

    public static boolean isHandle(String v) {
        return v != null && v.startsWith(PFX) && BY_HANDLE.containsKey(v);
    }

    private static boolean fresh(Entry e) {
        return e != null && (SystemClock.uptimeMillis() - e.ts) <= TTL_MS;
    }

    private static String register(int uid, String src, String raw) {
        String key = uid + "|" + canon(raw);
        String h = BY_KEY.get(key);
        if (h != null) {
            Entry e = BY_HANDLE.get(h);
            if (fresh(e)) return h;
        }
        h = PFX + SEQ.incrementAndGet();
        long now = SystemClock.uptimeMillis();
        BY_HANDLE.put(h, new Entry(raw, src, uid, now));
        BY_KEY.put(key, h);
        Slog.i(TAG, "substitute uid=" + uid + " src=" + src + " '" + raw + "' -> " + h);
        return h;
    }

    /** Replace every high-entropy token in untrusted content with its opaque handle. */
    public static String substitute(int uid, String src, String text) {
        if (text == null || text.isEmpty()) return text;
        Matcher m = TOKEN.matcher(text);
        StringBuffer out = new StringBuffer(text.length());
        while (m.find()) {
            String tok = m.group();
            String rep = highEntropy(tok) ? register(uid, src, tok) : tok;
            m.appendReplacement(out, Matcher.quoteReplacement(rep));
        }
        m.appendTail(out);
        return out.toString();
    }

    /** The raw untrusted value behind a handle (for this uid), or null. Used by the broker to unwrap. */
    public static String rawForHandle(int uid, String handle) {
        Entry e = BY_HANDLE.get(handle);
        return (e != null && e.uid == uid && fresh(e)) ? e.raw : null;
    }

    /** The source package a handle came from, or null. */
    public static String srcForHandle(String handle) {
        Entry e = BY_HANDLE.get(handle);
        return (fresh(e)) ? e.src : null;
    }

    /** Non-null if {@code value} is (the raw form of) a known untrusted value for this uid. */
    public static String handleForValue(int uid, String value) {
        String h = BY_KEY.get(uid + "|" + canon(value));
        return (h != null && fresh(BY_HANDLE.get(h))) ? h : null;
    }
}
