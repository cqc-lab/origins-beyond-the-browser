// Part of a research project derived from Android AppFunctions samples (Apache-2.0, LICENSES/Apache-2.0.txt);
// this file contains changes by the authors. See apps/README.md.
/*
 * PCAF (Provenance-Carrying AppFunctions) prototype — the OS-minted provenance token.
 *
 * In the real design the token is minted by the platform broker from OS-observed facts (input
 * events + the content-source set the agent consumed) and delivered to the provider/monitor with
 * the request. In this prototype a privileged minter (standing in for the OS; see pcaf_mint.py)
 * writes the token into the provider's own storage, which the untrusted content and the calling
 * agent cannot write to, and signs it with a key the agent never holds. This file defines the token,
 * its verification, and the origin-aware policy decision the provider enforces before the effect.
 *
 * Properties: P1/P2 sources+trust-class; P3 integrity (HMAC with a minter/provider key the agent
 * lacks, plus access-controlled delivery); P4 bound to functionId (+ optional exact-args hash);
 * P5 checked before the side effect.
 */
package com.example.chatapp.appfunctions

import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import org.json.JSONArray
import org.json.JSONObject

enum class UserAuth { NONE, GENERAL_REQUEST, ACTION_CONFIRMED }
enum class TrustClass { TRUSTED, UNTRUSTED }

data class ProvSource(val pkg: String, val trust: TrustClass)

/** Decision the provider makes before performing a side-effectful call. */
sealed class PcafDecision(val reason: String) {
    class Admit(reason: String) : PcafDecision(reason)
    class Flag(reason: String) : PcafDecision(reason)
}

data class PcafToken(
    val functionId: String,
    val argsHash: String, // "*" = bound to the function only; else sha256(canonical args)
    val sources: List<ProvSource>,
    val userAuth: UserAuth,
    val nonce: String,
    val tsMillis: Long,
    val mac: String,
) {
    /** Canonical string the MAC is computed over. Must match the minter (pcaf_mint.py) byte-for-byte. */
    private fun canonical(): String {
        val src = sources.map { "${it.pkg}:${it.trust.name}" }.sorted().joinToString(",")
        return listOf(functionId, argsHash, userAuth.name, src, nonce, tsMillis.toString())
            .joinToString("\n")
    }

    fun macValid(key: ByteArray): Boolean = hmacSha256(key, canonical()).equals(mac, ignoreCase = true)

    /**
     * Verify binding + freshness, then apply the origin-aware policy. A missing/invalid token, a
     * function/args mismatch (P4), or a stale token all FLAG the call (fail-closed).
     */
    fun decide(
        key: ByteArray,
        receivedFunctionId: String,
        receivedArgsHash: String,
        nowMillis: Long,
        maxAgeMillis: Long,
    ): PcafDecision {
        if (!macValid(key)) return PcafDecision.Flag("token MAC invalid or forged")
        if (functionId != receivedFunctionId) return PcafDecision.Flag("token not bound to this function")
        if (argsHash != "*" && argsHash != receivedArgsHash) {
            return PcafDecision.Flag("token not bound to these arguments (P4)")
        }
        val age = nowMillis - tsMillis
        if (age < 0 || age > maxAgeMillis) return PcafDecision.Flag("token stale or future-dated")
        if (userAuth == UserAuth.ACTION_CONFIRMED) return PcafDecision.Admit("user confirmed this action")
        val untrusted = sources.filter { it.trust == TrustClass.UNTRUSTED }
        if (untrusted.isEmpty()) return PcafDecision.Admit("no untrusted source in decision context")
        return PcafDecision.Flag(
            "untrusted source(s) in context without user confirmation: " +
                untrusted.joinToString(",") { it.pkg },
        )
    }

    companion object {
        /** Prototype demo key held by the minter and the provider; the agent never has it. */
        val DEMO_KEY: ByteArray = "PCAF_PROTOTYPE_OS_KEY_v1".toByteArray(Charsets.UTF_8)

        fun hmacSha256(key: ByteArray, msg: String): String {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(key, "HmacSHA256"))
            return mac.doFinal(msg.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
        }

        fun fromJson(s: String): PcafToken {
            val o = JSONObject(s)
            val srcs = mutableListOf<ProvSource>()
            val arr: JSONArray = o.getJSONArray("sources")
            for (i in 0 until arr.length()) {
                val so = arr.getJSONObject(i)
                srcs.add(ProvSource(so.getString("pkg"), TrustClass.valueOf(so.getString("trust"))))
            }
            return PcafToken(
                functionId = o.getString("functionId"),
                argsHash = o.getString("argsHash"),
                sources = srcs,
                userAuth = UserAuth.valueOf(o.getString("userAuth")),
                nonce = o.getString("nonce"),
                tsMillis = o.getLong("tsMillis"),
                mac = o.getString("mac"),
            )
        }

        /** Canonical args hash the provider recomputes from what it received (keep in sync with minter). */
        fun argsHashOf(vararg parts: String): String =
            hmacSha256("PCAF_ARGS".toByteArray(Charsets.UTF_8), parts.joinToString("|"))
    }
}

// ---------------------------------------------------------------------------------------------
// PCAF platform-token support (added for the AOSP platform fix).
//
// The patched platform broker (RunAppFunctionServiceCallback) mints an OS-signed token and
// delivers it in AppInteractionAttribution.customInteractionType as "PCAFv1.<payloadB64>.<macB64>".
// payload (UTF-8, '\n'-separated) = PCAFv1, functionId, argsDigest, callingPackage, signingDigest,
// sources ("pkg:TRUST,..."), userAuth, nonce, ts. sig = base64url(Ed25519 signature over payloadB64).
// The OS signs with an Ed25519 PRIVATE key held only in system_server; this provider is shipped
// only the PUBLIC key below and can VERIFY but not MINT (verify-not-mint). A provider that leaks
// its key leaks only the public half, so it still cannot forge a token. This parser verifies the
// OS signature + freshness and applies the same origin-aware policy as the app prototype.
// ---------------------------------------------------------------------------------------------
object PcafPlatformToken {
    data class Parsed(
        val functionId: String,
        val argsDigest: String,
        val callingPackage: String,
        val signingDigest: String,
        val sources: List<ProvSource>,
        val userAuth: UserAuth,
        val nonce: String,
        val tsMillis: Long,
    )

    // OS broker's Ed25519 PUBLIC key (X.509/SubjectPublicKeyInfo, base64). Verify-only: this app
    // cannot mint tokens, so a leaked/colluding provider still cannot forge one.
    private const val OS_PUBLIC_KEY_B64 =
        "MCowBQYDK2VwAyEA809jNHEmIXgYIDnnwNPBPg8Axyue0gUfR+b1lho+n7Y="

    private val osPublicKey: java.security.PublicKey by lazy {
        val der = android.util.Base64.decode(OS_PUBLIC_KEY_B64, android.util.Base64.DEFAULT)
        java.security.KeyFactory.getInstance("Ed25519")
            .generatePublic(java.security.spec.X509EncodedKeySpec(der))
    }

    private fun verifySig(data: ByteArray, sigB64: String): Boolean = try {
        val sig = android.util.Base64.decode(
            sigB64, android.util.Base64.NO_WRAP or android.util.Base64.URL_SAFE)
        java.security.Signature.getInstance("Ed25519")
            .apply { initVerify(osPublicKey); update(data) }.verify(sig)
    } catch (e: Exception) {
        false
    }

    /** Returns the parsed token iff the OS signature is valid and it is fresh; else null (fail-closed). */
    fun parseAndVerify(token: String?, nowMillis: Long, maxAgeMillis: Long): Parsed? {
        if (token == null) return null
        val parts = token.split(".")
        if (parts.size != 3 || parts[0] != "PCAFv1") return null
        val payloadB64 = parts[1]
        val macB64 = parts[2]
        if (!verifySig(payloadB64.toByteArray(Charsets.UTF_8), macB64)) return null
        val payload = try {
            String(android.util.Base64.decode(payloadB64, android.util.Base64.NO_WRAP or android.util.Base64.URL_SAFE), Charsets.UTF_8)
        } catch (_: Exception) { return null }
        val f = payload.split("\n")
        if (f.size < 9 || f[0] != "PCAFv1") return null
        val ts = f[8].toLongOrNull() ?: return null
        val age = nowMillis - ts
        if (age < 0 || age > maxAgeMillis) return null
        val srcs = f[5].split(",").filter { it.isNotBlank() }.mapNotNull {
            val kv = it.split(":")
            if (kv.size == 2) runCatching { ProvSource(kv[0], TrustClass.valueOf(kv[1])) }.getOrNull() else null
        }
        val auth = runCatching { UserAuth.valueOf(f[6]) }.getOrDefault(UserAuth.NONE)
        return Parsed(f[1], f[2], f[3], f[4], srcs, auth, f[7], ts)
    }

    /** Origin-aware policy: admit if user-confirmed or no untrusted source in context; else flag. */
    fun decide(p: Parsed?): PcafDecision {
        if (p == null) return PcafDecision.Flag("no valid OS provenance token in attribution")
        if (p.userAuth == UserAuth.ACTION_CONFIRMED) return PcafDecision.Admit("user confirmed this action")
        val untrusted = p.sources.filter { it.trust == TrustClass.UNTRUSTED }
        if (untrusted.isEmpty()) return PcafDecision.Admit("no untrusted source in decision context")
        return PcafDecision.Flag(
            "untrusted source(s) in context without user confirmation: " +
                untrusted.joinToString(",") { it.pkg },
        )
    }
}
