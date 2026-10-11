#!/usr/bin/env python3
# E2 follow-up: record the delivering identity (pkg|uid|cert) as a FACT at observe/mint time, but
# evaluate the trust POLICY (allowlisted package + configured cert) at decision time.
import os
F_LED = os.path.expanduser("~/aosp/frameworks/base/services/core/java/com/android/server/PcafSourceRefLedger.java")
s = open(F_LED, encoding="utf-8").read()
old = """    private static boolean refAuthenticated(String refId) {
        String s = REF_SRC.get(refId);
        return s != null && s.endsWith("|1");
    }
"""
new = """    /** Policy is evaluated at decision time against the identity facts recorded at delivery. */
    private static boolean refAuthenticated(String refId) {
        String s = REF_SRC.get(refId);
        if (s == null) return false;
        String[] p = s.split("\\\\|", -1);
        if (p.length < 3) return false;
        int uid;
        try { uid = Integer.parseInt(p[1]); } catch (NumberFormatException e) { return false; }
        String pkg = "-".equals(p[0]) ? null : p[0];
        String cert = "-".equals(p[2]) ? "" : p[2];
        return isTrustedBrowser(uid, pkg, cert);
    }
"""
assert s.count(old) == 1, "anchor"
s = s.replace(old, new)
open(F_LED, "w", encoding="utf-8").write(s)
print("E2 PATCH2 OK")
