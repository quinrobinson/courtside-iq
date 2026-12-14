package com.mycompany.courtsideiq

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

/**
 * Stub. The on-device AI bridge is debug-only until the local-first plan's
 * LF13 brings insights to parents. With no channel registered, the Dart side
 * gets MissingPluginException and treats the model as unavailable.
 */
object OnDeviceAi {
    @Suppress("UNUSED_PARAMETER")
    fun register(messenger: BinaryMessenger, context: Context) {}
}
