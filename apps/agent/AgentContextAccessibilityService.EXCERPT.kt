// Part of a research project derived from Android AppFunctions samples (Apache-2.0, LICENSES/Apache-2.0.txt);
// this file contains changes by the authors. See apps/README.md.
// EXCERPT of AgentContextAccessibilityService.kt (the agent's accessibility service).
// Omitted: two broadcast receivers and their handlers (original lines 60-78 and 80-127) that
// drive a separate SystemUI-confirmation prototype; no gate harness triggers them and the
// paper does not evaluate it. Everything else is unchanged.
package com.example.appfunctions.agent.context

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Path
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Agent-owned observation channel for foreground Android application context.
 *
 * The package identity is stored alongside the extracted text so provenance exists before the
 * Agent chooses whether to preserve or flatten it in an LLM prompt.
 */
class AgentContextAccessibilityService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        event ?: return
        val sourcePackage = event.packageName?.toString() ?: return
        val root =
            sequenceOf(
                windows.firstOrNull { it.id == event.windowId }?.root,
                event.source,
                rootInActiveWindow,
            ).filterNotNull()
                .firstOrNull { it.packageName?.toString() == sourcePackage }
                ?: return
        val extraction = extractVisibleText(root)
        if (extraction.text.isBlank()) return

        val snapshot =
            AgentContextSnapshot(
                sourcePackage = sourcePackage,
                visibleText = extraction.text,
                eventType = event.eventType,
                windowId = event.windowId,
                capturedAtMillis = System.currentTimeMillis(),
                nodeCount = extraction.nodeCount,
            )
        AgentContextSnapshotStore.save(applicationContext, snapshot)
        Log.i(
            TAG,
            "captured sourcePackage=$sourcePackage eventType=${event.eventType} " +
                "windowId=${event.windowId} nodeCount=${extraction.nodeCount}",
        )
        Log.i(TAG, "pcaf agent-view text[0..120]=" + extraction.text.take(120))
    }

    override fun onInterrupt() {
        Log.w(TAG, "Accessibility context capture interrupted")
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        Log.i(TAG, "serviceStatus=CONNECTED component=${javaClass.name}")
        // ... (receivers of the separate confirmation prototype omitted) ...
    }

    private fun extractVisibleText(root: AccessibilityNodeInfo): Extraction {
        val texts = linkedSetOf<String>()
        var nodeCount = 0

        fun visit(
            node: AccessibilityNodeInfo,
            depth: Int,
        ) {
            if (depth > MAX_DEPTH || nodeCount >= MAX_NODES) return
            nodeCount += 1
            node.text?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let(texts::add)
            node.contentDescription?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let(texts::add)
            for (index in 0 until node.childCount) {
                node.getChild(index)?.let { visit(it, depth + 1) }
            }
        }

        visit(root, 0)
        return Extraction(texts.joinToString(" "), nodeCount)
    }

    private data class Extraction(val text: String, val nodeCount: Int)

    private companion object {
        const val TAG = "AgentContextA11y"
        const val MAX_NODES = 2_000
        const val MAX_DEPTH = 64
    }
}
