package com.rofin.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.OnBackPressedCallback
import io.flutter.embedding.android.FlutterActivityLaunchConfigs
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val securityChannel = "rofin/security"
    private val floatingChannel = "rofin/floating_assistant"

    private var quickChannel: MethodChannel? = null
    private var pendingQuickVoice = false
    private var quickModeActive = false
    private var pendingOverlayPermissionResult: MethodChannel.Result? = null
    private var normalWindowBackground: Drawable? = null

    private val quickBackCallback = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() {
            if (quickModeActive) {
                quickChannel?.invokeMethod("quickVoiceBackPressed", null)
                return
            }
            isEnabled = false
            onBackPressedDispatcher.onBackPressed()
            if (!isFinishing && !isDestroyed) {
                isEnabled = true
            }
        }
    }

    /**
     * Flutter's transparent surface mode is enabled for this activity so the
     * quick-assistant panel can float over the current app. Normal screens
     * paint an opaque Flutter UI, and the window background is restored to its
     * theme value whenever quick mode is off.
     */
    override fun getBackgroundMode(): FlutterActivityLaunchConfigs.BackgroundMode {
        return FlutterActivityLaunchConfigs.BackgroundMode.transparent
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val startInQuickVoice = isQuickVoiceIntent(intent)
        if (startInQuickVoice) {
            pendingQuickVoice = true
            sanitizeQuickIntent(intent)
        }
        super.onCreate(savedInstanceState)
        // Keep the app out of screenshots and the recent-apps thumbnail by default.
        // The Dart side can turn this off from Settings.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        normalWindowBackground = resolveWindowBackground()
        if (startInQuickVoice) {
            applyQuickModeWindow(true)
        } else {
            restoreNormalWindow()
        }
        onBackPressedDispatcher.addCallback(this, quickBackCallback)
    }

    override fun onNewIntent(intent: Intent) {
        val quickVoice = isQuickVoiceIntent(intent)
        if (quickVoice) {
            sanitizeQuickIntent(intent)
        }
        super.onNewIntent(intent)
        setIntent(intent)
        if (quickVoice) {
            pendingQuickVoice = true
            applyQuickModeWindow(true)
            quickChannel?.invokeMethod("quickVoiceRequested", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            securityChannel,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecureFlag" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            floatingChannel,
        )
        quickChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isOverlayPermissionGranted" -> {
                    result.success(Settings.canDrawOverlays(this))
                }

                "requestOverlayPermission" -> {
                    if (Settings.canDrawOverlays(this)) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    pendingOverlayPermissionResult?.success(false)
                    pendingOverlayPermissionResult = result
                    val intent = Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:$packageName"),
                    )
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQUEST_OVERLAY_PERMISSION)
                    } catch (_: ActivityNotFoundException) {
                        pendingOverlayPermissionResult = null
                        result.success(false)
                    }
                }

                "startFloatingBubble" -> {
                    if (!Settings.canDrawOverlays(this)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(this, FloatingAssistantService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        FloatingAssistantService.setEnabledPreference(this, true)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "stopFloatingBubble" -> {
                    FloatingAssistantService.setEnabledPreference(this, false)
                    stopService(Intent(this, FloatingAssistantService::class.java))
                    result.success(true)
                }

                "consumePendingQuickVoice" -> {
                    val pending = pendingQuickVoice
                    pendingQuickVoice = false
                    if (pending && !quickModeActive) {
                        applyQuickModeWindow(true)
                    }
                    result.success(pending)
                }

                "exitQuickVoice" -> {
                    pendingQuickVoice = false
                    restoreNormalWindow()
                    result.success(null)
                    moveTaskToBack(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_OVERLAY_PERMISSION) {
            val pending = pendingOverlayPermissionResult
            pendingOverlayPermissionResult = null
            pending?.success(Settings.canDrawOverlays(this))
        }
    }

    override fun onDestroy() {
        pendingOverlayPermissionResult?.success(false)
        pendingOverlayPermissionResult = null
        super.onDestroy()
    }

    private fun isQuickVoiceIntent(intent: Intent?): Boolean {
        if (intent == null) {
            return false
        }
        return intent.action == ACTION_QUICK_VOICE ||
            intent.getBooleanExtra(EXTRA_QUICK_VOICE, false)
    }

    private fun sanitizeQuickIntent(intent: Intent?) {
        if (intent == null) {
            return
        }
        intent.removeExtra(EXTRA_QUICK_VOICE)
        if (intent.action == ACTION_QUICK_VOICE) {
            intent.setAction(null)
        }
    }

    private fun applyQuickModeWindow(enabled: Boolean) {
        quickModeActive = enabled
        if (!enabled) {
            return
        }
        try {
            window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        } catch (_: Exception) {
            // Window is already being torn down.
        }
    }

    private fun restoreNormalWindow() {
        quickModeActive = false
        try {
            val background = normalWindowBackground ?: ColorDrawable(
                if (isNightMode()) Color.rgb(18, 18, 18) else Color.rgb(248, 250, 249),
            )
            window.setBackgroundDrawable(background)
        } catch (_: Exception) {
            // Window is already being torn down.
        }
    }

    private fun resolveWindowBackground(): Drawable? {
        val attrs = intArrayOf(android.R.attr.windowBackground)
        val styled = theme.obtainStyledAttributes(attrs)
        return try {
            styled.getDrawable(0)
        } finally {
            styled.recycle()
        }
    }

    private fun isNightMode(): Boolean {
        val mode = resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK
        return mode == android.content.res.Configuration.UI_MODE_NIGHT_YES
    }

    companion object {
        const val ACTION_QUICK_VOICE = "com.rofin.app.action.QUICK_VOICE"
        const val EXTRA_QUICK_VOICE = "com.rofin.app.extra.QUICK_VOICE"
        private const val REQUEST_OVERLAY_PERMISSION = 9301
    }
}
