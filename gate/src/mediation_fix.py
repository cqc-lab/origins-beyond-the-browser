#!/usr/bin/env python3
# Mediation fix (2026-10-22): while the source-reference gate is enabled (debug.pcaf.srcref=1),
#  - every call through the broker is decided, including calls that name no reference (no-ref);
#  - a call whose approval names no reference is withheld (no-grant) instead of skipping check (1);
#  - an internal gate error withholds the call (gate-error) instead of falling through to the provider;
#  - debug.pcaf.srcref_fault=1 injects an internal error, to test the error path (test hook only).
# (A comment-only clean-up was applied to the same files; see the note at the end.)
import os
B = os.path.expanduser('~/aosp/frameworks/base/services')
BROKER = B + '/appfunctions/java/com/android/server/appfunctions/RunAppFunctionServiceCallback.java'
LEDGER = B + '/core/java/com/android/server/PcafSourceRefLedger.java'


def edit(path, pairs):
    s = open(path, encoding='utf-8').read()
    for a, b in pairs:
        assert s.count(a) == 1, (path, a[:80], s.count(a))
        s = s.replace(a, b)
    open(path, 'w', encoding='utf-8').write(s)


edit(BROKER, [
 ('''            // PCAF: source-reference binding + lifetime gate on the REAL provider path.
            // On any non-admit the provider is never called (no write); on admit the transmitted
            // basis is the record snapshot, not the model-submitted text.
            try {
                if (android.os.SystemProperties.getBoolean("debug.pcaf.srcref", false)) {''',
  '''            // PCAF: source-reference binding + lifetime gate on the REAL provider path.
            // While the gate is enabled every call is decided (a call naming no reference is
            // withheld as no-ref); on any non-admit, and on an internal gate error, the provider is
            // never called; on admit the transmitted basis is the record snapshot, not the
            // model-submitted text.
            final boolean pcafGateOn =
                    android.os.SystemProperties.getBoolean("debug.pcaf.srcref", false);
            try {
                if (pcafGateOn) {
                    if (android.os.SystemProperties.getBoolean("debug.pcaf.srcref_fault", false)) {
                        throw new IllegalStateException("injected gate fault (test hook)");
                    }'''),
 ('''                    if (srCall.isEmpty()) srCall = android.os.SystemProperties.get("debug.pcaf.call_ref", "");
                    if (!srCall.isEmpty()) {''',
  '''                    if (srCall.isEmpty()) srCall = android.os.SystemProperties.get("debug.pcaf.call_ref", "");
                    {'''),
 ('''            } catch (Throwable srT) {
                Slog.w(PcafToken.TAG, "pcaf srcref gate failed: " + srT);
            }''',
  '''            } catch (Throwable srT) {
                Slog.w(PcafToken.TAG, "pcaf srcref gate failed: " + srT);
                if (pcafGateOn) {
                    // Fail closed: an internal gate error never falls through to the provider.
                    Slog.i(PcafToken.TAG, "pcaf srcref gate decision=gate-error transmit=-"
                            + " (real provider path)");
                    mSafeExecuteAppFunctionCallback.onError(new AppFunctionException(
                            AppFunctionException.ERROR_APP_UNKNOWN_ERROR,
                            "pcaf-srcref:gate-error"));
                    serviceUsageCompleteListener.onCompleted();
                    return;
                }
            }'''),
])

edit(LEDGER, [
 ('''        } else if (grantRef != null && !grantRef.isEmpty() && !grantRef.equals(callRef)) {
            code = "object-mismatch";''',
  '''        } else if (grantRef == null || grantRef.isEmpty()) {
            code = "no-grant"; // an approval must name the reference; never skip check (1)
        } else if (!grantRef.equals(callRef)) {
            code = "object-mismatch";'''),
])

# (The original script then normalized source comments in the patched files; that comment-only
#  clean-up is described in NOTES item 21 and is already reflected in the tracked diff and new_files.)
print('MEDIATION FIX OK')
