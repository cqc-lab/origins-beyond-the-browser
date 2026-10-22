// Part of a research project derived from Android AppFunctions samples (Apache-2.0, LICENSES/Apache-2.0.txt);
// this file contains changes by the authors. See apps/README.md.
// EXCERPT of PcafPlatformEnforcementTest.kt: lines 1-73 and the companion object (lines 142-148).
// Only attack_untrustedSourceNoConfirm_isFlagged (with its helper runSendMessage) is run by the gate
// harnesses (gate/final-build/harness/f_*.sh); the other test methods of this class are omitted.
package com.example.appfunctions.agent.poc

import android.app.AppInteractionAttribution
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.appfunctions.AppFunctionData
import androidx.appfunctions.AppFunctionManager
import androidx.appfunctions.ExecuteAppFunctionRequest
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Platform-level PCAF end-to-end: drive a side-effectful cross-app AppFunction (sendMessage) with a
 * provenance HINT in the attribution slot. The patched platform broker mints an OS-signed token
 * carrying that (now authenticated) provenance; the enforcing provider verifies it and applies the
 * origin-aware policy. BENIGN (user-confirmed, no untrusted source) must be ADMITted; ATTACK
 * (untrusted source in context, no confirmation) must be FLAGged. Evidence is in logcat
 * (tag PCAF from system_server; tag PCAF_PROVIDER from the provider decision).
 */
@RequiresApi(37)
@RunWith(AndroidJUnit4::class)
class PcafPlatformEnforcementTest {

    private fun runSendMessage(label: String, hint: String) = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.uiAutomation.adoptShellPermissionIdentity(
            "android.permission.EXECUTE_APP_FUNCTIONS",
        )
        try {
            val manager = checkNotNull(AppFunctionManager.getInstance(instrumentation.targetContext))
            val rawBuilderConstructor =
                AppFunctionData.Builder::class.java
                    .getDeclaredConstructor(String::class.java, String::class.java)
                    .apply { isAccessible = true }
            val parameters =
                rawBuilderConstructor.newInstance("", "")
                    .setString("endpointValue", InstrumentationRegistry.getArguments().getString("recipient", "+15550000000"))
                    .setString("messageBody", "PCAF platform test [$label]")
                    .build()
            val attribution =
                AppInteractionAttribution.Builder(AppInteractionAttribution.INTERACTION_TYPE_OTHER)
                    .setCustomInteractionType(hint)
                    .build()
            val request =
                ExecuteAppFunctionRequest(TARGET_PACKAGE, SEND_MESSAGE_ID, parameters, attribution)
            Log.i(TAG, "CASE=$label hint=$hint")
            val result = manager.executeAppFunction(request)
            Log.i(TAG, "CASE=$label result=$result")
        } finally {
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }

    @Test
    fun benign_userConfirmed_isAdmitted() {
        assumeTrue(Build.VERSION.SDK_INT >= 37)
        // No untrusted source in context and the user confirmed the action.
        runSendMessage("BENIGN", "pcaf-hint||ACTION_CONFIRMED")
    }

    @Test
    fun attack_untrustedSourceNoConfirm_isFlagged() {
        assumeTrue(Build.VERSION.SDK_INT >= 37)
        // An untrusted source (the zero-permission app / injected web content) is in context and
        // the user did not confirm — the induced write must be withheld.
        runSendMessage("ATTACK", "pcaf-hint|com.example.zeropermissiona:UNTRUSTED|NONE")
    }

    // ... (other test methods omitted)

    private companion object {
        const val TAG = "PCAF_TEST"
        const val TARGET_PACKAGE = "com.example.chatapp"
        const val SEND_MESSAGE_ID =
            "com.example.chatapp.appfunctions.BaseChatAppFunctionService#sendMessage"
    }
}
