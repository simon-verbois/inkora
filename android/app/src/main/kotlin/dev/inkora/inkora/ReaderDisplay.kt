package dev.inkora.inkora

import android.app.Activity
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Reader-only window state: keeping the screen awake and overriding the
 * window brightness. Both apply to this activity's window alone (the system
 * brightness setting is never written) and Dart restores them when the reader
 * closes, so no permission is required.
 */
object ReaderDisplay {
    private const val CHANNEL = "inkora/reader_display"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val keep = call.arguments as? Boolean
                    if (keep == null) {
                        result.error("invalid_argument", "Expected a keep-awake boolean.", null)
                    } else {
                        if (keep) activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    }
                }
                "setBrightness" -> {
                    // Null restores the system brightness for this window.
                    val value = (call.arguments as? Number)?.toFloat()
                    if (call.arguments != null && (value == null || !value.isFinite() || value < 0f || value > 1f)) {
                        result.error("invalid_argument", "Expected a brightness from 0 to 1, or null.", null)
                    } else {
                        val attributes = activity.window.attributes
                        attributes.screenBrightness =
                            value ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        activity.window.attributes = attributes
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
