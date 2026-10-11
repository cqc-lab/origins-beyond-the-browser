#!/usr/bin/env python3
# E2 patch: bind browser origin stamps to the OS-authenticated delivering package (+ signing cert),
# and add an "unauthenticated-stamp" fail-closed check to the source-reference decision.
import os, shutil
BASE = os.path.expanduser("~/aosp/frameworks/base/services")
F_CONN = BASE + "/accessibility/java/com/android/server/accessibility/AbstractAccessibilityServiceConnection.java"
F_CB = BASE + "/accessibility/java/com/android/server/accessibility/PcafContentCapturingCallback.java"
F_LED = BASE + "/core/java/com/android/server/PcafSourceRefLedger.java"


def rep(path, old, new, count=1):
    s = open(path, encoding="utf-8").read()
    n = s.count(old)
    assert n == count, "%s: anchor found %dx (expected %d): %s" % (path, n, count, old.strip().splitlines()[0][:100])
    s = s.replace(old, new)
    open(path, "w", encoding="utf-8").write(s)
    print("patched", os.path.basename(path), "|", old.strip().splitlines()[0][:70])


for f in (F_CONN, F_CB, F_LED):
    if not os.path.exists(f + ".preE2"):
        shutil.copy(f, f + ".preE2")

# --- A) connection: resolve the SOURCE window's authenticated uid/package and hand it to the capture callback
rep(F_CONN,
"""        IAccessibilityInteractionConnectionCallback pcafBase = originalCallback;
        boolean pcafPip;
        synchronized (mLock) {
            final AccessibilityWindowInfo windowInfo =
                    mA11yWindowManager.findA11yWindowInfoByIdLocked(resolvedWindowId);
            pcafPip = !((windowInfo == null) || !windowInfo.isInPictureInPictureMode()
                || (pipActionReplacingConnection == null));
        }
""",
"""        IAccessibilityInteractionConnectionCallback pcafBase = originalCallback;
        boolean pcafPip;
        // PCAF E2: the SOURCE window interaction connection carries the OS-authenticated identity
        // of the app that delivers these nodes (uid from Binder at registration; package validated by
        // AccessibilitySecurityPolicy). Used to authenticate browser origin stamps.
        int pcafSrcUid = -1;
        String pcafSrcPkg = null;
        synchronized (mLock) {
            final AccessibilityWindowInfo windowInfo =
                    mA11yWindowManager.findA11yWindowInfoByIdLocked(resolvedWindowId);
            pcafPip = !((windowInfo == null) || !windowInfo.isInPictureInPictureMode()
                || (pipActionReplacingConnection == null));
            try {
                final RemoteAccessibilityConnection pcafSrc = mA11yWindowManager.getConnectionLocked(
                        mSystemSupport.getCurrentUserIdLocked(), resolvedWindowId);
                if (pcafSrc != null) {
                    pcafSrcUid = pcafSrc.getUid();
                    pcafSrcPkg = pcafSrc.getPackageName();
                }
            } catch (Throwable pcafSrcT) {
                // best effort; absence fails closed in the ledger (unauthenticated)
            }
        }
""")
rep(F_CONN,
    "pcafBase = new PcafContentCapturingCallback(pcafBase, getServiceUid());",
    "pcafBase = new PcafContentCapturingCallback(pcafBase, getServiceUid(), pcafSrcUid, pcafSrcPkg);")

# --- B) capture callback: carry source identity into the ledger observation
rep(F_CB,
"""    private final IAccessibilityInteractionConnectionCallback mInner;
    private final int mUid;

    PcafContentCapturingCallback(IAccessibilityInteractionConnectionCallback inner, int uid) {
        mInner = inner;
        mUid = uid;
    }
""",
"""    private final IAccessibilityInteractionConnectionCallback mInner;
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
""")
rep(F_CB,
"""                            com.android.server.PcafSourceRefLedger.observe(mUid, sref.toString(),
                                    stx == null ? "" : stx.toString());""",
"""                            com.android.server.PcafSourceRefLedger.observe(mUid, sref.toString(),
                                    stx == null ? "" : stx.toString(), mSrcUid, mSrcPkg);""")

# --- C) ledger: stamp authentication + decision check
rep(F_LED,
"""    private PcafSourceRefLedger() {}
""",
"""    private PcafSourceRefLedger() {}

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

    private static boolean refAuthenticated(String refId) {
        String s = REF_SRC.get(refId);
        return s != null && s.endsWith("|1");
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
""")
# record source identity for each minted reference (both mint paths), right before the MINT log
rep(F_LED,
"""                Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                        + (live ? "live" : "immutable") + " obj=" + p.obj + " doc=" + p.doc
                        + " org=" + canonOrigin(p.org) + " dig=" + p.dig + " (two-phase commit)");""",
"""                REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + p.obj, "-|-1|-|0"));
                Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                        + (live ? "live" : "immutable") + " obj=" + p.obj + " doc=" + p.doc
                        + " org=" + canonOrigin(p.org) + " dig=" + p.dig + " (two-phase commit)"
                        + " src=" + REF_SRC.get(refId));""")
rep(F_LED,
"""        Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                + (live ? "live" : "immutable") + " obj=" + obj + " doc=" + doc
                + " org=" + canonOrigin(org) + " dig=" + dig);""",
"""        REF_SRC.put(refId, OBJ_SRC.getOrDefault(uid + "|" + obj, "-|-1|-|0"));
        Slog.i(TAG, "SRCREF-MINT ref=" + refId + " marker=" + marker + " kind="
                + (live ? "live" : "immutable") + " obj=" + obj + " doc=" + doc
                + " org=" + canonOrigin(org) + " dig=" + dig + " src=" + REF_SRC.get(refId));""")
# decision: authenticated stamp required (fail closed) before any origin reasoning
rep(F_LED,
"""        } else if (grantRef != null && !grantRef.isEmpty() && !grantRef.equals(callRef)) {
            code = "object-mismatch";
        } else if (callOrg != null && !callOrg.isEmpty()""",
"""        } else if (grantRef != null && !grantRef.isEmpty() && !grantRef.equals(callRef)) {
            code = "object-mismatch";
        } else if (SystemProperties.getBoolean("debug.pcaf.srcref_auth", false)
                && !refAuthenticated(callRef)) {
            code = "unauthenticated-stamp"; // origin record not delivered by an allowlisted browser
        } else if (callOrg != null && !callOrg.isEmpty()""")
rep(F_LED,
"""                + " decision=" + code + " transmitDig=" + transmit);
        return code;""",
"""                + " decision=" + code + " transmitDig=" + transmit
                + " auth=" + SystemProperties.getBoolean("debug.pcaf.srcref_auth", false)
                + " src=" + (r == null ? "-" : REF_SRC.get(r.refId)));
        return code;""")
print("E2 PATCH OK")
