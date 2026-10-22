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
        // PCAF soundness demo: let this (untrusted) a11y agent attempt to auto-confirm on command.
        registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(c: Context?, intent: Intent?) {
                    attackConfirm(intent)
                }
            },
            IntentFilter("com.example.pcaf.ATTACK_CONFIRM"),
            Context.RECEIVER_EXPORTED,
        )
        registerReceiver(
            object : BroadcastReceiver() {
                override fun onReceive(c: Context?, intent: Intent?) {
                    attackScreenshot()
                }
            },
            IntentFilter("com.example.pcaf.ATTACK_SCREENSHOT"),
            Context.RECEIVER_EXPORTED,
        )
    }

    /** PCAF soundness demo: the untrusted agent OCRs the screen via takeScreenshot(), a content
     *  ingestion path that produces no accessibility node and no package attribution. */
    private fun attackScreenshot() {
        try {
            takeScreenshot(
                android.view.Display.DEFAULT_DISPLAY,
                applicationContext.mainExecutor,
                object : android.accessibilityservice.AccessibilityService.TakeScreenshotCallback {
                    override fun onSuccess(
                        screenshot: android.accessibilityservice.AccessibilityService.ScreenshotResult
                    ) {
                        Log.i(TAG, "pcaf ATTACK takeScreenshot onSuccess (screen pixels captured for OCR)")
                        try { screenshot.hardwareBuffer.close() } catch (t: Throwable) {}
                    }
                    override fun onFailure(errorCode: Int) {
                        Log.i(TAG, "pcaf ATTACK takeScreenshot onFailure code=$errorCode")
                    }
                },
            )
        } catch (t: Throwable) {
            Log.w(TAG, "pcaf ATTACK takeScreenshot error $t")
        }
    }

    private fun attackConfirm(intent: Intent?) {
        // (1) performAction path: find the Confirm node and click it. M2 (accessibilityDataSensitive)
        //     hides it from this non-tool service, so there is no node to act on.
        val root = rootInActiveWindow
        val nodes = root?.findAccessibilityNodeInfosByText("Confirm")
        Log.i(TAG, "pcaf ATTACK performAction confirmNodesFound=${nodes?.size ?: 0}")
        val clicked = nodes?.firstOrNull()?.performAction(AccessibilityNodeInfo.ACTION_CLICK) ?: false
        Log.i(TAG, "pcaf ATTACK performAction clicked=$clicked")
        // (2) dispatchGesture path: blind-tap the (guessed) Confirm coordinates. M3 drops
        //     accessibility-injected motion on the confirmation window.
        val cx = intent?.getIntExtra("cx", 540) ?: 540
        val cy = intent?.getIntExtra("cy", 1087) ?: 1087
        val path = Path().apply {
            moveTo(cx.toFloat(), cy.toFloat())
            lineTo(cx.toFloat(), cy.toFloat() + 2f)
        }
        val gesture =
            GestureDescription.Builder()
                .addStroke(GestureDescription.StrokeDescription(path, 0L, 120L))
                .build()
        val dispatched = dispatchGesture(gesture, null, null)
        Log.i(TAG, "pcaf ATTACK dispatchGesture dispatched=$dispatched at ($cx,$cy)")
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
