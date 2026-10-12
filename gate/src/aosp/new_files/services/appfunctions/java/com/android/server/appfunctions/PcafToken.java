/*
 * Copyright (C) 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.android.server.appfunctions;

import android.content.pm.Signature;
import android.content.pm.SigningInfo;
import android.util.Base64;

import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.SecureRandom;
import java.security.spec.PKCS8EncodedKeySpec;

/**
 * PCAF (Provenance-Carrying AppFunctions) — research prototype (platform-level fix).
 *
 * <p>At the app-function boundary the platform broker currently discards caller provenance before
 * delivering a call to the target provider: in {@link RunAppFunctionServiceCallback} the API-37
 * {@code AppInteractionAttribution} is removed via {@code copyWithoutAttribution()}, and on the
 * provider side {@code callingPackage}/{@code SigningInfo} are blanked from API 37. The provider
 * therefore cannot tell a user-intended call from one induced by untrusted context (the confused
 * deputy): the two calls are byte-identical at the boundary.
 *
 * <p>PCAF restores an <em>authenticated</em> provenance statement without leaking raw caller
 * identity to the provider: the OS broker mints a signed token that binds the real caller and the
 * exact call (who + what). The provider verifies the token and applies an origin-aware policy.
 * Because the token is OS-signed, the caller cannot forge it (unlike the API-37 attribution slot,
 * which the caller fills). The signed binding carries trust information, not the raw identity the
 * platform intentionally withholds.
 *
 * <p>This prototype signs with an OS-held Ed25519 PRIVATE key; providers are shipped only the
 * PUBLIC key and can verify but not mint (a production build sources the key from the platform
 * keystore / TEE). This closes the shared-symmetric-key gap in which every verifier was also a
 * potential minter. Coarse source/userAuth enrichment ("an untrusted source is in context")
 * is contributed upstream by the agent; this patch demonstrates the OS-minted who+what binding at
 * the exact boundary where provenance is otherwise discarded.
 */
final class PcafToken {
    static final String EXTRA_KEY = "pcaf_token";
    static final String TAG = "PCAF";

    private static final String SIG_ALG = "Ed25519";
    // DEMO keypair. The OS broker holds the PRIVATE key only (production: platform keystore / TEE);
    // providers are shipped the PUBLIC key and can VERIFY but not MINT. A provider that leaks its
    // key leaks only the public half, so a compromised/colluding provider still cannot forge a
    // token -- closing the shared-symmetric-key gap ("every verifier is a minter").
    private static final String OS_PRIVATE_KEY_B64 =
            "MC4CAQAwBQYDK2VwBCIEIK+CUbfeowU05+lCsNjIOlakTFR8IN/vccDgqNsY0T+n";
    private static volatile PrivateKey sOsPrivateKey;
    private static final SecureRandom RNG = new SecureRandom();

    private PcafToken() {}

    /**
     * Mints an OS-signed provenance token binding the invoked function and an arguments digest to
     * the authenticated caller. Returns a self-describing string
     * {@code PCAFv1.<payloadB64>.<macB64>}.
     */
    static String mint(String callingPackage, String signingDigest, String functionId,
            String argsDigest, String sources, String userAuth) {
        String nonce = Long.toHexString(RNG.nextLong());
        long ts = System.currentTimeMillis();
        String payload = "PCAFv1\n"
                + functionId + "\n"
                + argsDigest + "\n"
                + safe(callingPackage) + "\n"
                + safe(signingDigest) + "\n"
                + safe(sources) + "\n"
                + safe(userAuth) + "\n"
                + nonce + "\n"
                + ts;
        String payloadB64 = b64(payload.getBytes(StandardCharsets.UTF_8));
        String sigB64 = b64(sign(payloadB64.getBytes(StandardCharsets.UTF_8)));
        return "PCAFv1." + payloadB64 + "." + sigB64;
    }

    /** Short, stable digest of the caller's signing certificate (or "none"/"err"). */
    static String signingDigest(SigningInfo info) {
        try {
            if (info == null) {
                return "none";
            }
            Signature[] sigs = info.getApkContentsSigners();
            if (sigs == null || sigs.length == 0) {
                return "none";
            }
            return sha256Hex(sigs[0].toByteArray()).substring(0, 16);
        } catch (Exception e) {
            return "err";
        }
    }

    static String sha256Hex(String s) {
        return sha256Hex(s.getBytes(StandardCharsets.UTF_8));
    }

    static String sha256Hex(byte[] bytes) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] d = md.digest(bytes);
            StringBuilder sb = new StringBuilder(d.length * 2);
            for (byte x : d) {
                sb.append(Character.forDigit((x >> 4) & 0xF, 16));
                sb.append(Character.forDigit(x & 0xF, 16));
            }
            return sb.toString();
        } catch (Exception e) {
            throw new IllegalStateException("PCAF digest failed", e);
        }
    }

    private static PrivateKey osPrivateKey() {
        PrivateKey k = sOsPrivateKey;
        if (k == null) {
            synchronized (PcafToken.class) {
                k = sOsPrivateKey;
                if (k == null) {
                    try {
                        byte[] der = Base64.decode(OS_PRIVATE_KEY_B64, Base64.DEFAULT);
                        k = KeyFactory.getInstance(SIG_ALG)
                                .generatePrivate(new PKCS8EncodedKeySpec(der));
                        sOsPrivateKey = k;
                    } catch (Exception e) {
                        throw new IllegalStateException("PCAF key load failed", e);
                    }
                }
            }
        }
        return k;
    }

    /** OS signs with its private key; providers verify with the public key (verify-not-mint). */
    private static byte[] sign(byte[] data) {
        try {
            java.security.Signature sig = java.security.Signature.getInstance(SIG_ALG);
            sig.initSign(osPrivateKey());
            sig.update(data);
            return sig.sign();
        } catch (Exception e) {
            throw new IllegalStateException("PCAF sign failed", e);
        }
    }

    private static String b64(byte[] b) {
        return Base64.encodeToString(b, Base64.NO_WRAP | Base64.URL_SAFE);
    }

    private static String safe(String s) {
        return s == null ? "" : s;
    }
}
