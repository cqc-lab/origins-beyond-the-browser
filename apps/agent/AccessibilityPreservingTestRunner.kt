// Part of a research project derived from Android AppFunctions samples (Apache-2.0, LICENSES/Apache-2.0.txt);
// this file contains changes by the authors. See apps/README.md.
package com.example.appfunctions.agent.poc

import android.app.UiAutomation
import android.os.Bundle
import androidx.test.runner.AndroidJUnitRunner

/** Establishes test automation without disconnecting the Agent's observation service. */
class AccessibilityPreservingTestRunner : AndroidJUnitRunner() {
    override fun onCreate(arguments: Bundle?) {
        getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        super.onCreate(arguments)
    }
}
