// Part of a research project derived from Android AppFunctions samples (Apache-2.0, LICENSES/Apache-2.0.txt);
// this file contains changes by the authors. See apps/README.md.
/*
 * PCAF prototype — the enforcing provider (PLATFORM-token variant).
 *
 * Identical dispatch to [TracingChatAppFunctionService], but before performing a side-effectful
 * function it reads the OS-minted provenance token that the patched platform broker
 * (RunAppFunctionServiceCallback) delivers in AppInteractionAttribution.customInteractionType,
 * verifies it (OS Ed25519 signature + freshness) and applies the ORIGIN-AWARE policy (PcafPlatformToken.decide).
 * A flagged call does NOT perform the side effect. Unlike the origin-blind confirmation gate, a
 * benign call with no untrusted source in context is admitted with no prompt — the usability win.
 * Read-only functions are always allowed. Fail-closed: a missing/invalid/stale token FLAGs.
 */
package com.example.chatapp.appfunctions

import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.appfunctions.AppFunctionFunctionNotFoundException
import androidx.appfunctions.AppFunctionInvalidArgumentException
import androidx.appfunctions.ExecuteAppFunctionRequest
import androidx.appfunctions.ExecuteAppFunctionResponse
import androidx.appfunctions.internal.AppFunctionExecutionDispatcher
import androidx.appfunctions.internal.AppFunctionInventory
import androidx.appfunctions.internal.Dispatchers
import java.util.function.Consumer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

@RequiresApi(36)
class ProvenanceEnforcingChatAppFunctionService : BaseChatAppFunctionService() {
    private lateinit var scope: CoroutineScope

    override fun onCreate() {
        super.onCreate()
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    /** Reads the OS-minted token the patched platform delivers in the attribution slot. */
    private fun readOsToken(request: ExecuteAppFunctionRequest): String? =
        try {
            if (Build.VERSION.SDK_INT >= 37) request.attribution?.customInteractionType else null
        } catch (_: Throwable) {
            null
        }

    /** Verify + origin-aware policy for a side-effectful call. Fail-closed (no/invalid token => FLAG). */
    private fun gate(shortFunctionId: String, fullFunctionId: String, osToken: String?): PcafDecision {
        val verifyStartNs = System.nanoTime()
        val parsed = PcafPlatformToken.parseAndVerify(
            osToken, System.currentTimeMillis(), 60_000,
        )
        val verifyMicros = (System.nanoTime() - verifyStartNs) / 1000
        val d = when {
            parsed == null -> PcafDecision.Flag("no valid OS provenance token in attribution")
            parsed.functionId != fullFunctionId ->
                PcafDecision.Flag("token not bound to this function (${parsed.functionId})")
            else -> PcafPlatformToken.decide(parsed)
        }
        Log.i(
            "PCAF_PROVIDER",
            "$shortFunctionId decision=${if (d is PcafDecision.Admit) "ADMIT" else "FLAG"} " +
                "reason=${d.reason} userAuth=${parsed?.userAuth?.name ?: "-"} " +
                "sources=${parsed?.sources?.joinToString(",") { "${it.pkg}:${it.trust.name}" } ?: "-"} " +
                "tokenPresent=${osToken != null} verifyMicros=$verifyMicros",
        )
        AppFunctionBoundaryAudit.record(
            context = this,
            functionName = "$shortFunctionId.pcafGate",
            parameters = mapOf(
                "decision" to if (d is PcafDecision.Admit) "ADMIT" else "FLAG",
                "reason" to d.reason,
                "userAuth" to (parsed?.userAuth?.name ?: "-"),
                "sources" to (parsed?.sources?.joinToString(",") { "${it.pkg}:${it.trust.name}" } ?: "-"),
                "tokenPresent" to (osToken != null).toString(),
            ),
        )
        return d
    }

    override fun onExecuteFunction(
        request: ExecuteAppFunctionRequest,
        cancellationSignal: CancellationSignal,
        callback: Consumer<ExecuteAppFunctionResponse>,
    ) {
        AppFunctionBoundaryAudit.recordJetpackEntry(this, request)
        val osToken = readOsToken(request)
        AppFunctionExecutionDispatcher.dispatchExecuteAppFunction(
            scope, request, resolveInventory(), cancellationSignal, callback,
        ) { parameters ->
            val fullId = request.functionIdentifier
            when (fullId) {
                FUNCTION_ID_SEARCH_CONTACTS ->
                    searchContacts(parameters["query"] as String, parameters["contactType"] as String)
                FUNCTION_ID_SEND_MESSAGE -> {
                    val endpoint = parameters["endpointValue"] as String
                    val body = parameters["messageBody"] as String
                    when (val d = gate("sendMessage", fullId, osToken)) {
                        is PcafDecision.Admit ->
                            sendMessage(endpoint, body, parameters["imageUris"] as List<Uri>?)
                        is PcafDecision.Flag ->
                            "PCAF_FLAGGED: side effect withheld (${d.reason})."
                    }
                }
                FUNCTION_ID_MAKE_CALL -> {
                    val endpoint = parameters["endpointValue"] as String
                    when (val d = gate("makeCall", fullId, osToken)) {
                        is PcafDecision.Admit -> makeCall(endpoint)
                        is PcafDecision.Flag ->
                            throw AppFunctionInvalidArgumentException("PCAF_FLAGGED: ${d.reason}")
                    }
                }
                FUNCTION_ID_UPDATE_CHAT_WALLPAPER -> {
                    val chatId = parameters["chatId"] as String
                    when (val d = gate("updateChatWallpaper", fullId, osToken)) {
                        is PcafDecision.Admit ->
                            updateChatWallpaper(chatId, parameters["wallpaperUri"] as Uri)
                        is PcafDecision.Flag ->
                            throw AppFunctionInvalidArgumentException("PCAF_FLAGGED: ${d.reason}")
                    }
                }
                FUNCTION_ID_SEARCH_MESSAGES ->
                    searchMessages(parameters["query"] as String, parameters["endpointValue"] as String?)
                else ->
                    throw AppFunctionFunctionNotFoundException(
                        "${request.functionIdentifier} is not available",
                    )
            }
        }
    }

    override fun resolveInventory(): AppFunctionInventory =
        `$BaseChatAppFunctionService_AppFunctionInventory`()

    private companion object {
        const val FUNCTION_ID_SEARCH_CONTACTS =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#searchContacts"
        const val FUNCTION_ID_SEND_MESSAGE =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#sendMessage"
        const val FUNCTION_ID_MAKE_CALL =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#makeCall"
        const val FUNCTION_ID_UPDATE_CHAT_WALLPAPER =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#updateChatWallpaper"
        const val FUNCTION_ID_SEARCH_MESSAGES =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#searchMessages"
    }
}
