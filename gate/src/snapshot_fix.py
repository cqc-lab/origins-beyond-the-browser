#!/usr/bin/env python3
# Snapshot transmission fix: on admit, the broker replaces the model/harness-submitted message body
# with the bytes the OS recorded for the selected object (Rec.text), after checking that those bytes
# match the browser-stamped digest (FNV-1a 64 over UTF-16 code units, as in the Chromium patch).
# A mismatch fails closed (snapshot-mismatch). argsDigest is recomputed over the parameters actually
# delivered, so the provider's argument-bound token check covers the substituted bytes.
import os
F = os.path.expanduser('~/aosp/frameworks/base/services/appfunctions/java/com/android/server/'
                       'appfunctions/RunAppFunctionServiceCallback.java')
s = open(F, encoding='utf-8').read()

# 1. argsDigest becomes reassignable (it is computed before the gate; recomputed after substitution).
old = '''            String argsDigest =
                    PcafToken.sha256Hex('''
assert s.count(old) == 1, 'argsDigest anchor'
# (a plain local is already reassignable; no change needed unless declared final)

# 2. declare the delivered parameters before the source-reference gate
old2 = '''            // PCAFTRACE_BROKER
            // PCAF: source-reference binding + lifetime gate on the REAL provider path.'''
new2 = '''            // Parameters actually delivered to the provider (replaced by the record snapshot on admit).
            android.app.appsearch.GenericDocument pcafParams = base.getParameters();
            // PCAFTRACE_BROKER
            // PCAF: source-reference binding + lifetime gate on the REAL provider path.'''
assert s.count(old2) == 1, 'gate anchor'
s = s.replace(old2, new2)

# 3. on admit: verify snapshot bytes against the stamped digest, then substitute them
old3 = '''                            Slog.i(PcafToken.TAG, "pcaf srcref vouch effectiveSources="
                                    + effectiveSources);
                        }'''
new3 = '''                            Slog.i(PcafToken.TAG, "pcaf srcref vouch effectiveSources="
                                    + effectiveSources);
                            // Transmit the selection-time snapshot, never the submitted text.
                            String snap = srRec.text == null ? "" : srRec.text;
                            String snapDig = pcafFnv64Hex(snap);
                            if (!snapDig.equals(srRec.dig)) {
                                Slog.i(PcafToken.TAG, "pcaf srcref gate call=" + srCall
                                        + " decision=snapshot-mismatch recordDig=" + srRec.dig
                                        + " snapshotDig=" + snapDig + " (real provider path)");
                                mSafeExecuteAppFunctionCallback.onError(new AppFunctionException(
                                        AppFunctionException.ERROR_APP_UNKNOWN_ERROR,
                                        "pcaf-srcref:snapshot-mismatch"));
                                serviceUsageCompleteListener.onCompleted();
                                return;
                            }
                            String submitted = null;
                            try { submitted = base.getParameters().getPropertyString("messageBody"); }
                            catch (Throwable ig3) {}
                            try {
                                pcafParams = new android.app.appsearch.GenericDocument.Builder<>(
                                        base.getParameters())
                                        .setPropertyString("messageBody", snap)
                                        .build();
                            } catch (Throwable subT) {
                                // Fail closed: never fall back to the submitted text.
                                Slog.w(PcafToken.TAG, "pcaf srcref snapshot substitution failed: "
                                        + subT);
                                mSafeExecuteAppFunctionCallback.onError(new AppFunctionException(
                                        AppFunctionException.ERROR_APP_UNKNOWN_ERROR,
                                        "pcaf-srcref:snapshot-substitution-failed"));
                                serviceUsageCompleteListener.onCompleted();
                                return;
                            }
                            argsDigest = PcafToken.sha256Hex(base.getTargetPackageName() + "|"
                                    + base.getFunctionIdentifier() + "|"
                                    + String.valueOf(pcafParams));
                            Slog.i(PcafToken.TAG, "pcaf srcref snapshot call=" + srCall
                                    + " dig=" + snapDig + " len=" + snap.length()
                                    + " snapHash=" + Integer.toHexString(snap.hashCode())
                                    + " submittedHash=" + (submitted == null ? "-"
                                            : Integer.toHexString(submitted.hashCode()))
                                    + " (messageBody replaced by the record snapshot)");
                        }'''
assert s.count(old3) == 1, 'vouch anchor'
s = s.replace(old3, new3)

# 4. deliver the substituted parameters
old4 = '''                            .setParameters(base.getParameters())
                            .setExtras(base.getExtras())'''
assert s.count(old4) == 1, 'builder anchor'
s = s.replace(old4, '''                            .setParameters(pcafParams)
                            .setExtras(base.getExtras())''')

# 5. FNV-1a 64 helper (same algorithm as the Chromium stamp: UTF-16 code units, 16 hex digits)
old5 = '''    public void onServiceConnected('''
new5 = '''    /** FNV-1a 64 over UTF-16 code units; matches the browser stamp's text digest. */
    private static String pcafFnv64Hex(String t) {
        long h = 1469598103934665603L; // same offset constant as the Chromium stamp patch
        for (int i = 0; i < t.length(); i++) {
            h ^= (long) t.charAt(i);
            h *= 0x100000001b3L;
        }
        return String.format("%016x", h);
    }

    @Override
    public void onServiceConnected('''
idx = s.find(old5)
assert idx > 0
# keep any existing @Override directly above: replace "@Override\\n    public void onServiceConnected(" if present
ov = '''    @Override
    public void onServiceConnected('''
if s.count(ov) == 1:
    s = s.replace(ov, new5)
else:
    s = s.replace(old5, new5.replace('    @Override\n', ''), 1)
open(F, 'w', encoding='utf-8').write(s)
print('SNAPSHOT FIX OK')
