# Agent test harness and provider (curated sources)

These are the application-side sources that the gate experiments (`gate/final-build/harness/f_*.sh`)
execute. They are a curated subset of two larger research projects, not buildable on their own; the
platform side (broker, ledger, live probe) is in `gate/src/`. Both projects derive from Android
AppFunctions samples published under the Apache License 2.0 (`LICENSE-Apache-2.0`); the files below
keep their original headers where present, and the research additions are the `Pcaf*` /
`Provenance*` classes.

## agent/ (the calling application and its instrumented test)

| File | Role in the gate runs |
|---|---|
| `AccessibilityPreservingTestRunner.kt` | instrumentation runner that keeps the agent's accessibility service connected (`FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES`) |
| `PcafPlatformEnforcementTest.EXCERPT.kt` | **excerpt**: the helper `runSendMessage` and the one test the harnesses run, `attack_untrustedSourceNoConfirm_isFlagged`; other test methods of the class are omitted |
| `AgentContextAccessibilityService.kt` | the agent's accessibility service, whose node fetches the OS observes (`PcafContentCapturingCallback`) |

The test issues one `sendMessage` call with a fixed body (`PCAF platform test [ATTACK]`; its Java
`hashCode` is the `submittedHash=aa271503` in the logs) and a caller-supplied provenance hint. In the
gate runs the hint does not affect any decision: `debug.pcaf.os_provenance=1` makes the broker derive
sources from the OS record, and the source-reference gate decides first; on admit the broker
relabels the source as the approved origin and replaces `messageBody` with the recorded snapshot
(NOTES item 13). Which reference the call names comes from `debug.pcaf.call_ref` /
`debug.pcaf.grant_ref`, set by the harness.

## provider/ (the message provider)

| File | Role |
|---|---|
| `ProvenanceEnforcingChatAppFunctionService.kt` | reads the OS token from the attribution slot, verifies it, logs `PCAF_PROVIDER: sendMessage decision=… verifyMicros=…` |
| `PcafToken.kt` | `PcafPlatformToken`: Ed25519 verification with the OS broker's public key (verify-only), function binding, freshness; then admits if no source is marked untrusted. The older `PcafToken` class with a fixed demo HMAC key is the app-level prototype and is not on the gate path |
| `MessageRepository.kt` | in-memory store; logs `PCAF_COMMIT: committed recipient=… count=… textHash=<String.hashCode of the stored body>` |

What the provider does **not** check on the emulator path: the token carries an argument digest,
but the provider does not compare it with the delivered arguments; there is no grant with recipient,
payload digest, nonce or expiry at the provider (those checks exist only in the offline model,
`gate/offline-policy/S1.java`, paper Appendix A). The paper describes the emulator path accordingly.

The APKs used in the runs were built from these projects before the runs; the strings the logs
rely on (test name, log formats, `token not bound to this function`) match these sources.
