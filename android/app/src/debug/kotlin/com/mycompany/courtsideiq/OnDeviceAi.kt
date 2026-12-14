package com.mycompany.courtsideiq

import android.content.Context
import android.os.Build
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * On-device AI bridge (local-first plan, LF4). DEBUG BUILDS ONLY for now.
 *
 * Same channel and calls as the iOS side (ios/Runner/AppDelegate.swift):
 *   status   -> {"available": Boolean, "reason": String}
 *   download -> starts the Gemini Nano download if the phone supports it
 *   generate -> {"system", "prompt", "shape"} -> the model's raw reply text
 *
 * Gemini Nano has no separate system-prompt field and no guided JSON without
 * extra build tooling, so the system and user prompts are sent as one text and
 * the reply is plain text that the Dart parser cleans up (fences, dashes).
 */
object OnDeviceAi {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var model: GenerativeModel? = null

    private fun client(): GenerativeModel = model ?: Generation.getClient().also { model = it }

    fun register(messenger: BinaryMessenger, @Suppress("UNUSED_PARAMETER") context: Context) {
        MethodChannel(messenger, "courtside_iq/ondevice_ai").setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < 26) {
                if (call.method == "status") {
                    result.success(mapOf("available" to false, "reason" to "android_too_old"))
                } else {
                    result.error("unavailable", "Needs Android 8 or newer", null)
                }
                return@setMethodCallHandler
            }
            when (call.method) {
                "status" -> scope.launch {
                    try {
                        val status = withContext(Dispatchers.IO) { client().checkStatus() }
                        result.success(
                            mapOf(
                                "available" to (status == FeatureStatus.AVAILABLE),
                                "reason" to when (status) {
                                    FeatureStatus.AVAILABLE -> "available"
                                    FeatureStatus.DOWNLOADABLE -> "downloadable"
                                    FeatureStatus.DOWNLOADING -> "downloading"
                                    else -> "unavailable"
                                },
                            ),
                        )
                    } catch (e: Exception) {
                        result.success(mapOf("available" to false, "reason" to "error: ${e.message}"))
                    }
                }
                "download" -> scope.launch {
                    try {
                        var outcome = "started"
                        client().download().collect { s ->
                            when (s) {
                                is DownloadStatus.DownloadFailed -> outcome = "failed: ${s.e.message}"
                                DownloadStatus.DownloadCompleted -> outcome = "completed"
                                else -> {}
                            }
                        }
                        result.success(outcome)
                    } catch (e: Exception) {
                        result.error("download_failed", e.message, null)
                    }
                }
                "generate" -> {
                    val system = call.argument<String>("system")
                    val prompt = call.argument<String>("prompt")
                    if (system == null || prompt == null) {
                        result.error("bad_args", "system and prompt are required", null)
                        return@setMethodCallHandler
                    }
                    scope.launch {
                        try {
                            val response = withContext(Dispatchers.IO) {
                                client().generateContent(
                                    generateContentRequest(TextPart("$system\n\n$prompt")) {
                                        temperature = 0.3f
                                        maxOutputTokens = 512
                                    },
                                )
                            }
                            result.success(response.candidates.firstOrNull()?.text ?: "")
                        } catch (e: Exception) {
                            result.error("generation_failed", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
