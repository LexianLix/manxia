package io.manxia.manxia

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel
import android.view.Display
import android.view.KeyEvent
import android.view.WindowManager
import android.content.Intent
import android.os.Build
import android.os.Bundle

class MainActivity : FlutterActivity() {
    @Suppress("DEPRECATION")
    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        // Flutter 3.47 GLES can terminate Linux x86 software emulators.
        // https://github.com/flutter/flutter/issues/192736
        // Retain hardware rendering defaults on physical devices.
        val x86 = Build.SUPPORTED_ABIS.any { it == "x86" || it == "x86_64" }
        val avd = Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish"
        if (x86 && avd) {
            args.remove(FlutterShellArgs.ARG_ENABLE_IMPELLER)
            args.add(FlutterShellArgs.ARG_DISABLE_IMPELLER)
        }
        return args
    }

    private var volumeKeys = false
    private var channel: MethodChannel? = null
    private var updates: AppUpdateInstaller? = null
    private var networkMonitor: NetworkMonitor? = null
    private var scriptSourceHost: ScriptSourceHost? = null
    private var sharedLinks: MethodChannel? = null
    private var pendingSharedText: String? = null
    private var readingWidget: MethodChannel? = null
    private var pendingWidgetBook: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingSharedText = savedInstanceState?.getString("pendingComicShare")
        pendingWidgetBook = savedInstanceState?.getString("pendingWidgetBook")
        if (savedInstanceState == null) {
            receiveShare(intent)
            pendingWidgetBook = ContinueReadingWidget.selectedBook(this, intent)
        }
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighRefreshRate()
    }

    @Suppress("DEPRECATION")
    private fun enableHighRefreshRate() {
        try {
            val activeDisplay: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                windowManager.defaultDisplay
            }
            if (activeDisplay != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val current = activeDisplay.mode
                val best = activeDisplay.supportedModes
                    .filter {
                        it.physicalWidth == current.physicalWidth &&
                            it.physicalHeight == current.physicalHeight
                    }
                    .maxByOrNull { it.refreshRate }
                if (best != null) {
                    val params = window.attributes
                    if (params.preferredDisplayModeId != best.modeId ||
                        params.preferredRefreshRate != best.refreshRate
                    ) {
                        params.preferredDisplayModeId = best.modeId
                        params.preferredRefreshRate = best.refreshRate
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            params.layoutInDisplayCutoutMode =
                                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                        }
                        window.attributes = params
                    }
                }
            }
        } catch (error: Exception) {
            android.util.Log.w("Manxia", "Unable to unlock high refresh rate", error)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("pendingComicShare", pendingSharedText)
        outState.putString("pendingWidgetBook", pendingWidgetBook)
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveShare(intent)
        ContinueReadingWidget.selectedBook(this, intent)?.let { book ->
            pendingWidgetBook = book
            readingWidget?.invokeMethod("available", null)
        }
    }

    private fun receiveShare(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT) ?: return
        if (text.length !in 1..8192) return
        pendingSharedText = text.toString()
        sharedLinks?.invokeMethod("available", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        readingWidget = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/reading-widget")
        readingWidget?.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    val book = pendingWidgetBook
                    pendingWidgetBook = null
                    result.success(book)
                }
                "publish" -> result.success(ContinueReadingWidget.publish(this, call.arguments as? Map<*, *>))
                "setCover" -> {
                    ContinueReadingWidget.setCover(this, call.argument<String>("cover"), call.argument<ByteArray>("bytes"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        sharedLinks = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/shared-comic")
        sharedLinks?.setMethodCallHandler { call, result ->
            if (call.method == "take") {
                val text = pendingSharedText
                pendingSharedText = null
                result.success(text)
            } else {
                result.notImplemented()
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            scriptSourceHost = ScriptSourceHost(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        }
        networkMonitor = NetworkMonitor(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/network").setMethodCallHandler { call, result ->
            if (call.method == "state") result.success(networkMonitor?.state()) else result.notImplemented()
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/network-events").setStreamHandler(networkMonitor)
        try { RetiredFollowReminders.clear(this) } catch (error: Exception) {
            android.util.Log.w("Manxia", "Unable to retire legacy reminder", error)
        }
        updates = AppUpdateInstaller(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val installedAbi = when (applicationInfo.nativeLibraryDir.substringAfterLast('/')) {
                        "arm64" -> "arm64-v8a"
                        "arm" -> "armeabi-v7a"
                        "x86_64" -> "x86_64"
                        else -> null
                    }
                    val abis = Build.SUPPORTED_ABIS.toList()
                    result.success(mapOf("abis" to if (installedAbi in abis) listOf(installedAbi) + abis.filter { it != installedAbi } else abis))
                }
                "install" -> updates?.install(call.argument<String>("path") ?: "", result)
                else -> result.notImplemented()
            }
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.manxia/device")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "volumeKeys" -> { volumeKeys = call.arguments == true; result.success(null) }
                "brightness" -> {
                    val value = (call.arguments as? Number)?.toFloat() ?: -1f
                    window.attributes = window.attributes.apply {
                        screenBrightness = if (value < 0) -1f else value.coerceIn(0.01f, 1f)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (volumeKeys && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) {
            channel?.invokeMethod("volume", if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) 1 else -1)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }
    override fun onDestroy() {
        readingWidget?.setMethodCallHandler(null)
        readingWidget = null
        sharedLinks?.setMethodCallHandler(null)
        sharedLinks = null
        scriptSourceHost?.close()
        networkMonitor?.close()
        updates?.close()
        super.onDestroy()
    }
    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        if (volumeKeys && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) return true
        return super.onKeyUp(keyCode, event)
    }
}
