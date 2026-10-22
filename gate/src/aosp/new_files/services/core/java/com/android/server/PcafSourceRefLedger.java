/*
 * PCAF (Provenance-Carrying AppFunctions) research prototype -- source-reference binding.
 *
 * A source reference is the trusted, OS-held record for a SELECTED web object. It is minted only
 * from a trusted selection event (never asserted by the agent) and carries one consistent tuple:
 *   (object id, document-instance id, origin, digest of the selected bytes, kind).
 * The browser stamps these fields per node ("pcaf:srcref"); the OS a11y ingestion captures them
 * (OBSERVED) and the trusted selection commits one of them as a reference (BY_REF). The agent only
 * ever receives an opaque refId; it cannot mint a reference or rebind an origin to another object.
 *
 * At execution the provider resolves the call's refId to its record and applies an ORDERED check:
 *   object binding -> record<->object binding -> origin eligibility -> lifetime (for live refs).
 * The provider acts on the snapshot the reference denotes (record digest/bytes), never on the text
 * the model submitted. Guarantee is scoped to the origin of the object USED IN EXECUTION.
 *
 * In-memory, TTL-bounded, gated by debug.pcaf.srcref; nothing here runs unless that is set.
 */
package com.android.server;

import android.os.SystemClock;
import android.os.SystemProperties;
import android.util.Slog;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;

public final class PcafSourceRefLedger {
    private static final String TAG = "PcafSrcRef";
    private static final long TTL_MS = 180_000;
    private static final String PFX = "pcaf-s";
    private static final AtomicInteger SEQ = new AtomicInteger();

    private static final class Obs {
        final String doc, org, dig, text; final long ts;
        Obs(String doc, String org, String dig, String text, long ts) {
            this.doc = doc; this.org = org; this.dig = dig; this.text = text; this.ts = ts;
        }
    }
    public static final class Rec {
        public final String refId, obj, doc, org, dig, text; public final boolean live;
        public final int uid; public final long ts;
        Rec(String refId, int uid, String obj, String doc, String org, String dig, String text,
            boolean live, long ts) {
            this.refId = refId; this.uid = uid; this.obj = obj; this.doc = doc; this.org = org;
            this.dig = dig; this.text = text; this.live = live; this.ts = ts;
        }
    }

    // obj-level current observation (uid|obj -> latest), and minted references (refId -> record).
    private static final ConcurrentHashMap<String, Obs> OBSERVED = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, Rec> BY_REF = new ConcurrentHashMap<>();
    // one ref per (uid|marker) within the TTL, so a repeated fetch does not mint duplicates.
    private static final ConcurrentHashMap<String, String> BY_MARKER = new ConcurrentHashMap<>();
    // ---------------- live-reference re-validation at decision time ----------------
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
        /** null = cannot verify (no connection of that uid, or no reply in time);
         *  found=false = the delivering app no longer has the node. */
        Probed fetch(int windowId, long sourceNodeId, int srcUid);
    }
    private static volatile LiveProbe LIVE_PROBE;
    public static void setLiveProbe(LiveProbe p) { LIVE_PROBE = p; }
    /** uid|obj -> "windowId|sourceNodeId" of the latest observation; refId -> the same at mint. */
    private static final ConcurrentHashMap<String, String> OBJ_LOC = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, String> REF_LOC = new ConcurrentHashMap<>();
    private static final class Pend {
        final String obj, doc, org, dig, text; final long ts;
        Pend(String o, String d, String g, String di, String t, long ts) {
            obj=o; doc=d; org=g; dig=di; text=t; this.ts=ts;
        }
    }
    private static final ConcurrentHashMap<String, Pend> PENDING = new ConcurrentHashMap<>();

    private PcafSourceRefLedger() {}

    // ---------------- PCAF E2: stamp authentication (delivering package + signing cert) ----------------
    /** refId -> "pkg|uid|cert|auth" recorded at mint time from the observation that minted it. */
    private static final ConcurrentHashMap<String, String> REF_SRC = new ConcurrentHashMap<>();
    /** uid|obj -> "pkg|uid|cert|auth" for the latest observation of that object. */
    private static final ConcurrentHashMap<String, String> OBJ_SRC = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<String, String> CERT_CACHE = new ConcurrentHashMap<>();

    private static String hex(byte[] b) {
        StringBuilder sb = new StringBuilder();
        for (byte x : b) sb.append(String.format("%02x", x));
        return sb.toString();
    }

    /** SHA-256 of the first APK-contents signer of pkg, resolved through the OS package manager. */
    private static String signerSha256(String pkg, int uid) {
        if (pkg == null) return "";
        String c = CERT_CACHE.get(pkg);
        if (c != null) return c;
        String out = "";
        try {
            android.content.pm.IPackageManager ipm = android.app.AppGlobals.getPackageManager();
            android.content.pm.PackageInfo pi = ipm.getPackageInfo(pkg,
                    android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES,
                    android.os.UserHandle.getUserId(uid));
            if (pi != null && pi.signingInfo != null) {
                android.content.pm.Signature[] sg = pi.signingInfo.getApkContentsSigners();
                if (sg != null && sg.length > 0) {
                    java.security.MessageDigest md = java.security.MessageDigest.getInstance("SHA-256");
                    out = hex(md.digest(sg[0].toByteArray()));
                }
            }
        } catch (Throwable t) {
            Slog.w(TAG, "signerSha256 failed pkg=" + pkg + ": " + t);
        }
        CERT_CACHE.put(pkg, out);
        return out;
    }

    /** Is the delivering app an allowlisted browser (package AND, if configured, signing cert)? */
    private static boolean isTrustedBrowser(int srcUid, String srcPkg, String cert) {
        if (srcUid < 0 || srcPkg == null || srcPkg.isEmpty()) return false;
        String allow = SystemProperties.get("debug.pcaf.trusted_browsers", "org.chromium.content_shell_apk");
        boolean pkgOk = false;
        for (String a : allow.split(",")) if (!a.isEmpty() && a.trim().equals(srcPkg)) pkgOk = true;
        if (!pkgOk) return false;
        String want = SystemProperties.get("debug.pcaf.trusted_browser_cert", "");
        if (want.isEmpty()) return true;
        return cert != null && !cert.isEmpty() && want.equalsIgnoreCase(cert);
    }

    private static String srcRecord(int srcUid, String srcPkg) {
        String cert = signerSha256(srcPkg, srcUid);
        boolean auth = isTrustedBrowser(srcUid, srcPkg, cert);
        return (srcPkg == null ? "-" : srcPkg) + "|" + srcUid + "|" + (cert.isEmpty() ? "-" : cert)
                + "|" + (auth ? "1" : "0");
    }

    /** Policy is evaluated at decision time against the identity facts recorded at delivery. */
    private static boolean refAuthenticated(String refId) {
        String s = REF_SRC.get(refId);
        if (s == null) return false;
        String[] p = s.split("\\|", -1);
        if (p.length < 3) return false;
        int uid;
        try { uid = Integer.parseInt(p[1]); } catch (NumberFormatException e) { return false; }
        String pkg = "-".equals(p[0]) ? null : p[0];
        String cert = "-".equals(p[2]) ? "" : p[2];
        return isTrustedBrowser(uid, pkg, cert);
    }

    /** As below, also recording where the node lives (window, accessibility node id) so a live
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
        String[] p = s.split("\\|", -1);
        try { return p.length > 1 ? Integer.parseInt(p[1]) : -1; } catch (NumberFormatException e) { return -1; }
    }

    /** OS a11y delivery records the stamp together with the delivering app authenticated identity. */
    public static void observe(int uid, String srcref, String text, int srcUid, String srcPkg) {
        if (!SystemProperties.getBoolean("debug.pcaf.srcref", false)) return;
        if (srcref == null || srcref.isEmpty()) return;
        String[] f0 = parse(srcref);
        if (!f0[0].isEmpty()) {
            String rec = srcRecord(srcUid, srcPkg);
            OBJ_SRC.put(uid + "|" + f0[0], rec);
            if (SystemProperties.getBoolean("debug.pcaf.srcref_auth_log", false)) {
                Slog.i(TAG, "SRCREF-STAMP-SRC obj=" + f0[0] + " src=" + rec);
            }
        }
        observe(uid, srcref, text);
    }

    /** scheme://authority, dropping any path/query/fragment. */
    public static String canonOrigin(String s) {
        if (s == null) return "";
        s = s.trim();
        int p = s.indexOf("://");
        if (p < 0) return s;
        int q = s.indexOf('/', p + 3);
        return (q < 0 ? s : s.substring(0, q));
    }

    private static boolean fresh(long ts) {
        return (SystemClock.uptimeMillis() - ts) <= TTL_MS;
    }

    /** Parse the browser-stamped "pcaf:srcref" tuple "obj=..;doc=..;org=..;dig=..". */
    public static String[] parse(String ref) {
        String obj = "", doc = "", org = "", dig = "";
        if (ref != null) {
            for (String kv : ref.split(";")) {
                int e = kv.indexOf('=');
                if (e < 0) continue;
                String k = kv.substring(0, e), v = kv.substring(e + 1);
                if (k.equals("obj")) obj = v;
                else if (k.equals("doc")) doc = v;
                else if (k.equals("org")) org = v;
                else if (k.equals("dig")) dig = v;
            }
        }
        return new String[] {obj, doc, org, dig};
    }

    /** OS a11y ingestion records the current stamp for an object; also drives a pending selection. */
    public static void observe(int uid, String srcref, String text) {
        if (!SystemProperties.getBoolean("debug.pcaf.srcref", false)) return;
        if (srcref == null || srcref.isEmpty()) return;
        String[] f = parse(srcref);
        String obj = f[0], doc = f[1], org = f[2], dig = f[3];
        if (obj.isEmpty()) return;
        long now = SystemClock.uptimeMillis();
        OBSERVED.put(uid + "|" + obj, new Obs(doc, org, dig, text, now));
        String ph = SystemProperties.get("debug.pcaf.srcref_phase", "off");
        if (!"off".equals(ph)) { maybeArmOrCommit(uid, obj, doc, org, dig, text, ph); return; }
        maybeSelect(uid, obj, doc, org, dig, text, now);
    }

    /** Trusted selection commit: mint a reference for the first object whose text matches the
     *  OS-supplied marker (debug.pcaf.srcref_select). Models a user selecting a specific object on a
     *  trusted surface; the agent is not involved and cannot trigger this. */
    /** Two-phase selection: arm a pending (object, document-instance), then commit only if that
     *  document-instance is still current. A real navigation between arm and commit aborts. */
    private static void maybeArmOrCommit(int uid, String obj, String doc, String org, String dig,
                                         String text, String phase) {
        String marker = SystemProperties.get("debug.pcaf.srcref_select", "");
        if (marker.isEmpty()) return;
        String pk = uid + "|" + marker;
        if ("arm".equals(phase)) {
            if (text == null || !text.contains(marker) || PENDING.containsKey(pk)) return;
            String selOrg = SystemProperties.get("debug.pcaf.srcref_select_org", "");
            if (!selOrg.isEmpty() && !canonOrigin(org).equals(canonOrigin(selOrg))) return;
            PENDING.put(pk, new Pend(obj, doc, org, dig, text, SystemClock.uptimeMillis()));
            Slog.i(TAG, "SRCREF-ARM marker=" + marker + " obj=" + obj + " doc=" + doc
                    + " org=" + canonOrigin(org));
        } else if ("commit".equals(phase)) {
            // Decide only when the selected object itself is re-observed in this pass.
            if (text == null || !text.contains(marker)) return;
            String selOrgC = SystemProperties.get("debug.pcaf.srcref_select_org", "");
            if (!selOrgC.isEmpty() && !canonOrigin(org).equals(canonOrigin(selOrgC))) return;
            Pend p = PENDING.remove(pk);
            if (p == null) return;
            // Still current iff the selected object is now delivered from the armed document instance.
            boolean consistent = p.doc.equals(doc);
            if (consistent) {
                boolean live = "live".equals(SystemProperties.get("debug.pcaf.srcref_kind",
                        "immutable"));
                String refId = PFX + SEQ.incrementAndGet();
                BY_REF.put(refId, new Rec(refId, uid, p.obj, p.doc, p.org, p.dig, p.text, live,
                        SystemClock.uptimeMillis()));
                REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + p.obj, "-|-1|-|0"));
                REF_LOC.put(refId, OBJ_LOC.getOrDefault(uid + "|" + p.obj, ""));
                Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                        + (live ? "live" : "immutable") + " obj=" + p.obj + " doc=" + p.doc
                        + " org=" + canonOrigin(p.org) + " dig=" + p.dig + " (two-phase commit)"
                        + " src=" + REF_SRC.get(refId));
            } else {
                Slog.i(TAG, "SRCREF-COMMIT-ABORT marker=" + marker + " armedDoc=" + p.doc
                        + " currentDoc=" + doc
                        + " no longer current (document replaced before commit); no reference minted");
            }
        }
    }

    private static void maybeSelect(int uid, String obj, String doc, String org, String dig,
                                    String text, long now) {
        String marker = SystemProperties.get("debug.pcaf.srcref_select", "");
        if (marker.isEmpty() || text == null || !text.contains(marker)) return;
        String selOrg = SystemProperties.get("debug.pcaf.srcref_select_org", "");
        if (!selOrg.isEmpty() && !canonOrigin(org).equals(canonOrigin(selOrg))) return;
        String mkey = uid + "|" + marker + "|" + canonOrigin(selOrg);
        String existing = BY_MARKER.get(mkey);
        if (existing != null && fresh(BY_REF.get(existing) == null ? 0 : BY_REF.get(existing).ts)) {
            return; // already committed for this marker within TTL
        }
        boolean live = "live".equals(SystemProperties.get("debug.pcaf.srcref_kind", "immutable"));
        // consistency: the observation we are about to commit must be stable for this object.
        Obs o = OBSERVED.get(uid + "|" + obj);
        if (o == null || !o.doc.equals(doc) || !o.org.equals(org)) {
            Slog.w(TAG, "SRCREF-MINT-ABORT inconsistent record at commit marker=" + marker
                    + " obj=" + obj);
            return;
        }
        String refId = PFX + SEQ.incrementAndGet();
        BY_REF.put(refId, new Rec(refId, uid, obj, doc, org, dig, text, live, now));
        BY_MARKER.put(mkey, refId);
        REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + obj, "-|-1|-|0"));
        REF_LOC.put(refId, OBJ_LOC.getOrDefault(uid + "|" + obj, ""));
        Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                + (live ? "live" : "immutable") + " obj=" + obj + " doc=" + doc
                + " org=" + canonOrigin(org) + " dig=" + dig + " src=" + REF_SRC.get(refId));
    }

    public static Rec get(String refId) {
        if (refId == null) return null;
        Rec r = BY_REF.get(refId);
        return (r != null && fresh(r.ts)) ? r : null;
    }

    private static boolean approvedContains(String approvedCsv, String canonOrg) {
        if (approvedCsv == null || approvedCsv.isEmpty()) return false;
        for (String a : approvedCsv.split(",")) {
            if (!a.isEmpty() && canonOrigin(a).equals(canonOrg)) return true;
        }
        return false;
    }

    /** Ordered provider-side decision on the real path. Returns a reason code; on "admit" the caller
     *  must transmit the RECORD snapshot (dig/text), not the model-submitted payload. */
    public static String decide(int uid, String callRef, String grantRef, String callOrg,
                                String approvedCsv) {
        String code;
        String transmit = "-";
        Rec r = null;
        if (callRef == null || callRef.isEmpty()) {
            code = "no-ref";
        } else if ((r = get(callRef)) == null) {
            code = "unknown-ref";
        } else if (grantRef == null || grantRef.isEmpty()) {
            code = "no-grant"; // an approval must name the reference; never skip check (1)
        } else if (!grantRef.equals(callRef)) {
            code = "object-mismatch";
        } else if (SystemProperties.getBoolean("debug.pcaf.srcref_auth", false)
                && !refAuthenticated(callRef)) {
            code = "unauthenticated-stamp"; // origin record not delivered by an allowlisted browser
        } else if (callOrg != null && !callOrg.isEmpty()
                && !canonOrigin(callOrg).equals(canonOrigin(r.org))) {
            code = "bind-mismatch";
        } else if (SystemProperties.getBoolean("debug.pcaf.srcref_origin", true)
                && approvedCsv != null && !approvedCsv.isEmpty()
                && !approvedContains(approvedCsv, canonOrigin(r.org))) {
            code = "origin-policy";
        } else {
            // lifetime: a live reference is re-validated now, against the browser's current
            // stamp for the same node, fetched by the OS through the delivering window.
            if (r.live) {
                String loc = REF_LOC.getOrDefault(r.refId, "");
                int winId = -1; long nodeId = -1;
                try {
                    String[] lp = loc.split("\\|");
                    winId = Integer.parseInt(lp[0]); nodeId = Long.parseLong(lp[1]);
                } catch (Throwable ignore) { }
                LiveProbe probe = LIVE_PROBE;
                Probed pr = (probe == null || winId < 0) ? null
                        : probe.fetch(winId, nodeId, recordedSrcUid(r.refId));
                String why;
                if (pr == null) {
                    code = "stale-unverified";
                    why = probe == null ? "no probe"
                            : (winId < 0 ? "no location" : "no connection or no reply");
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
            } else {
                code = "admit"; transmit = r.dig; // immutable snapshot survives navigation
            }
        }
        Slog.i(TAG, "SRCREF-DECIDE call=" + callRef + " grant=" + grantRef + " callOrg="
                + (callOrg == null ? "" : canonOrigin(callOrg)) + " approved=[" + approvedCsv + "]"
                + (r == null ? " rec=none" : " rec(obj=" + r.obj + ",doc=" + r.doc + ",org="
                    + canonOrigin(r.org) + ",dig=" + r.dig + ",kind=" + (r.live ? "live" : "immutable")
                    + ")")
                + " decision=" + code + " transmitDig=" + transmit
                + " auth=" + SystemProperties.getBoolean("debug.pcaf.srcref_auth", false)
                + " src=" + (r == null ? "-" : REF_SRC.get(r.refId)));
        return code;
    }

    /** Probe entry: run a decision from props so a harness can exercise the real ledger without
     *  routing an IPC call. Fires only when debug.pcaf.srcref_decide=1. */
    public static void maybeDecideFromProps(int uid) {
        if (!SystemProperties.getBoolean("debug.pcaf.srcref_decide", false)) return;
        decide(uid,
                SystemProperties.get("debug.pcaf.call_ref", ""),
                SystemProperties.get("debug.pcaf.grant_ref", ""),
                SystemProperties.get("debug.pcaf.call_org", ""),
                SystemProperties.get("debug.pcaf.approved_origins", ""));
    }
}
