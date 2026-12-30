package dev.inkora.inkora

import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowInsets
import android.view.WindowInsetsController
import androidx.lifecycle.lifecycleScope
import dk.nota.flutterreadium.ReadiumReader
import kotlinx.coroutines.launch
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var immersiveReading = false
    private var ebookPresentation: EbookPresentation? = null

    /**
     * Asks once for the notification permission the update download shows its
     * progress with. The download does not wait for the answer, and refusing it
     * only means no notification.
     */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 4101)
        }
    }

    private var stopObservingUpdate: (() -> Unit)? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        preferHighRefreshRate()
    }

    // Android may leave a Flutter app at 60 Hz on a faster screen unless it
    // asks. The system setting still wins when the user limits the screen.
    @Suppress("DEPRECATION")
    private fun preferHighRefreshRate() {
        val screen = windowManager.defaultDisplay
        val current = screen.mode
        val fastest = screen.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = fastest.modeId }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ebookPresentation = EbookPresentation(this, flutterEngine.dartExecutor.binaryMessenger)
        // Fixed, read-only scalar probe for real input-device lifecycle tests.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/input_configuration")
            .setMethodCallHandler { call, result ->
                if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE == 0 || call.method != "snapshot") {
                    result.notImplemented()
                } else {
                    val config = resources.configuration
                    result.success(mapOf(
                        "instance" to System.identityHashCode(this),
                        "keyboard" to config.keyboard,
                        "keyboardHidden" to config.keyboardHidden,
                        "hardKeyboardHidden" to config.hardKeyboardHidden,
                        "navigation" to config.navigation,
                        "navigationHidden" to config.navigationHidden,
                    ))
                }
            }
        // Self-update of the GitHub build (see AppUpdateInstaller and UpdateDownloadService); Dart only calls it there.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/app_update")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installApk" -> result.success(AppUpdateInstaller.install(this, call.argument<String>("path")!!))
                        "startDownload" -> {
                            askForNotifications()
                            result.success(UpdateDownloadService.start(
                                this,
                                url = call.argument<String>("url")!!,
                                path = call.argument<String>("path")!!,
                                sha256 = call.argument<String>("sha256")!!,
                                version = call.argument<String>("version")!!,
                                size = call.argument<Number>("size")?.toLong() ?: -1,
                                texts = call.argument<Map<String, String>>("texts")!!,
                            ))
                        }
                        "downloadStatus" -> result.success(UpdateDownload.last)
                        "cancelDownload" -> {
                            UpdateDownloadService.cancel(call.arguments as String)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    val code = if (call.method == "installApk") "install_failed" else "update_download_failed"
                    result.error(code, error.message, null)
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/app_update/events")
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                        onCancel(null)
                        val transferId = arguments as? String
                        val current = transferId?.let(UpdateDownload::stateFor)
                        if (current == null) {
                            events.error("update_download_failed", "The update transfer is no longer available.", null)
                            return
                        }
                        stopObservingUpdate = UpdateDownload.listen { state ->
                            if (state["transferId"] == transferId) events.success(state)
                        }
                        events.success(current)
                    }

                    override fun onCancel(arguments: Any?) {
                        stopObservingUpdate?.invoke()
                        stopObservingUpdate = null
                    }
                },
            )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/download_background")
            .setMethodCallHandler { call, result ->
                try {
                    DownloadBackground.initialize(this)
                    when (call.method) {
                        "foreground" -> {
                            val thread = DownloadBackground.worker?.thread
                            DownloadBackground.pause()
                            Thread {
                                thread?.join(20_000)
                                val stillRunning = thread?.isAlive == true
                                if (!stillRunning) DownloadBackground.resetInterrupted()
                                runOnUiThread {
                                    if (stillRunning) result.error("busy", "Background transfer is stopping.", null)
                                    else result.success(null)
                                }
                            }.start()
                        }
                        "enqueue" -> {
                            val arguments = call.arguments as Map<*, *>
                            DownloadBackground.enqueue(arguments["tasks"] as List<Map<String, Any?>>, arguments["headers"] as Map<String, String>, arguments["wifiOnly"] as Boolean)
                            result.success(null)
                        }
                        "results" -> result.success(DownloadBackground.results())
                        "accounts" -> result.success(DownloadBackground.accounts())
                        "excludeFromBackup" -> result.success(null) // App backup is disabled in the manifest.
                        "acknowledge" -> { DownloadBackground.remove(call.arguments as String); result.success(null) }
                        "cancelAccount" -> { DownloadBackground.cancelAccount(call.arguments as String); result.success(null) }
                        "status" -> result.success(DownloadBackground.status())
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) { result.error("background_transfer", "Native transfer unavailable.", null) }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/ebook_selection")
            .setMethodCallHandler { call, result ->
                if (call.method != "clear") {
                    result.notImplemented()
                } else {
                    // A finished custom ActionMode leaves WebView's selection active.
                    // Clear only that transient selection; never accept arbitrary script.
                    lifecycleScope.launch {
                        try {
                            ReadiumReader.epubEvaluateJavascript(
                                "window.getSelection()?.removeAllRanges();"
                            )
                            result.success(true)
                        } catch (_: Exception) {
                            // A reader may have closed while the action completed.
                            result.success(false)
                        }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/reader_network_policy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "current" -> result.success(readerNetworkPolicy(this))
                    // Dart subscribes to push events only when they exist.
                    "events" -> result.success(true)
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/reader_network_policy/events")
            .setStreamHandler(NetworkPolicyEvents(applicationContext))
        ReaderDisplay.register(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "inkora/reader_system_ui")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setImmersive" -> {
                        val immersive = call.arguments as? Boolean
                        if (immersive == null) {
                            result.error("invalid_argument", "Expected an immersive boolean.", null)
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            immersiveReading = immersive
                            applyReaderSystemUi()
                            result.success(true)
                        } else {
                            // Dart uses Flutter's legacy immersive implementation below API 30.
                            result.success(false)
                        }
                    }
                    "statusBarVisible" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            result.success(window.decorView.rootWindowInsets
                                ?.isVisible(WindowInsets.Type.statusBars()))
                        } else {
                            result.success(null)
                        }
                    }
                    "navigationBarVisible" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            result.success(window.decorView.rootWindowInsets
                                ?.isVisible(WindowInsets.Type.navigationBars()))
                        } else {
                            result.success(null)
                        }
                    }
                    "systemBarsHidden" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            val insets = window.decorView.rootWindowInsets
                            result.success(insets != null &&
                                !insets.isVisible(WindowInsets.Type.statusBars()) &&
                                !insets.isVisible(WindowInsets.Type.navigationBars()))
                        } else {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        DownloadBackground.pause()
    }

    override fun onDestroy() {
        stopObservingUpdate?.invoke()
        stopObservingUpdate = null
        ebookPresentation?.close()
        ebookPresentation = null
        super.onDestroy()
    }

    override fun onStop() {
        super.onStop()
        DownloadBackground.foreground = false
        try { DownloadBackground.initialize(this); DownloadBackground.schedule() } catch (_: Exception) { /* Retry when app opens. */ }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyReaderSystemUi()
    }

    private fun applyReaderSystemUi() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.let { controller ->
                controller.systemBarsBehavior =
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                if (immersiveReading) {
                    // Full screen hides both bars; a swipe from an edge reveals
                    // them briefly.
                    controller.hide(WindowInsets.Type.systemBars())
                } else {
                    controller.show(WindowInsets.Type.systemBars())
                }
            }
        }
    }
}
