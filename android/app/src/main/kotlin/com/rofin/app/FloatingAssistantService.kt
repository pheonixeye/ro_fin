package com.rofin.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.ImageView
import kotlin.math.abs

/**
 * Draws the draggable floating mic bubble over other apps and opens Rofin's
 * quick assistant when tapped.
 *
 * This service only manages the system overlay and its foreground notification.
 * Assistant logic, encrypted storage, and speech recognition remain in the
 * single existing Flutter engine.
 */
class FloatingAssistantService : Service() {
    private var windowManager: WindowManager? = null
    private var bubbleView: ImageView? = null
    private var bubbleParams: WindowManager.LayoutParams? = null

    private var screenWidth = 0
    private var screenHeight = 0
    private var bubbleSizePx = 0
    private var touchSlop = 0

    private var initialX = 0
    private var initialY = 0
    private var initialTouchX = 0f
    private var initialTouchY = 0f
    private var moved = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        touchSlop = ViewConfiguration.get(this).scaledTouchSlop
        bubbleSizePx = dp(56)
        createNotificationChannel()
        try {
            startForegroundWithNotification()
        } catch (_: Exception) {
            isRunning = false
            stopSelf()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (bubbleView == null) {
            try {
                addBubble()
            } catch (_: Exception) {
                stopSelf()
                return START_NOT_STICKY
            }
        }
        isRunning = bubbleView != null
        return START_STICKY
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val view = bubbleView ?: return
        val params = bubbleParams ?: return
        updateScreenMetrics()
        params.x = params.x.coerceIn(0, (screenWidth - bubbleSizePx).coerceAtLeast(0))
        params.y = params.y.coerceIn(0, (screenHeight - bubbleSizePx).coerceAtLeast(0))
        try {
            windowManager?.updateViewLayout(view, params)
        } catch (_: Exception) {
            // The window can already be gone while the service is stopping.
        }
    }

    override fun onDestroy() {
        isRunning = false
        bubbleView?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {
                // Already detached by the system.
            }
        }
        bubbleView = null
        bubbleParams = null
        windowManager = null
        super.onDestroy()
    }

    private fun addBubble() {
        val manager = getSystemService(WINDOW_SERVICE) as WindowManager
        windowManager = manager
        updateScreenMetrics()

        val margin = dp(8)

        val view = ImageView(this).apply {
            setImageResource(R.drawable.ic_floating_assistant)
            scaleType = ImageView.ScaleType.FIT_CENTER
            contentDescription = getString(R.string.floating_assistant_button_desc)
            elevation = dp(8).toFloat()
            isClickable = true
            setPadding(dp(2), dp(2), dp(2), dp(2))
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke(dp(1), Color.parseColor("#33000000"))
            }
        }

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val params = WindowManager.LayoutParams(
            bubbleSizePx,
            bubbleSizePx,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = (screenWidth - bubbleSizePx - margin).coerceAtLeast(0)
            y = (screenHeight / 3).coerceAtLeast(0)
        }

        view.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    moved = false
                    true
                }

                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - initialTouchX
                    val dy = event.rawY - initialTouchY
                    if (!moved && (abs(dx) > touchSlop || abs(dy) > touchSlop)) {
                        moved = true
                    }
                    if (moved) {
                        params.x = (initialX + dx.toInt()).coerceIn(
                            0,
                            (screenWidth - bubbleSizePx).coerceAtLeast(0),
                        )
                        params.y = (initialY + dy.toInt()).coerceIn(
                            0,
                            (screenHeight - bubbleSizePx).coerceAtLeast(0),
                        )
                        try {
                            manager.updateViewLayout(view, params)
                        } catch (_: Exception) {
                            // Ignore bursts while the window is being detached.
                        }
                    }
                    true
                }

                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        openQuickAssistant()
                    }
                    true
                }

                MotionEvent.ACTION_CANCEL -> true
                else -> false
            }
        }

        manager.addView(view, params)
        bubbleView = view
        bubbleParams = params
    }

    private fun openQuickAssistant() {
        val intent = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_QUICK_VOICE
            putExtra(MainActivity.EXTRA_QUICK_VOICE, true)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )
        }
        try {
            startActivity(intent)
        } catch (_: Exception) {
            // Android may briefly refuse a background activity start; the
            // bubble remains available for the next tap.
        }
    }

    private fun updateScreenMetrics() {
        val manager = windowManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = manager.currentWindowMetrics.bounds
            screenWidth = bounds.width()
            screenHeight = bounds.height()
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            manager.defaultDisplay.getRealMetrics(metrics)
            screenWidth = metrics.widthPixels
            screenHeight = metrics.heightPixels
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.floating_assistant_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun startForegroundWithNotification() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle(getString(R.string.floating_assistant_notification_title))
            .setContentText(getString(R.string.floating_assistant_notification_text))
            .setSmallIcon(R.drawable.ic_stat_floating_assistant)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun dp(value: Int): Int {
        return (value * resources.displayMetrics.density).toInt()
    }

    companion object {
        const val CHANNEL_ID = "rofin_floating_assistant"
        const val NOTIFICATION_ID = 4201
        private const val PREFS_NAME = "rofin_floating_assistant"
        private const val PREF_ENABLED = "enabled"

        @Volatile
        var isRunning: Boolean = false
            private set

        fun setEnabledPreference(context: Context, enabled: Boolean) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(PREF_ENABLED, enabled)
                .apply()
        }

        fun isEnabledPreference(context: Context): Boolean {
            return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(PREF_ENABLED, false)
        }
    }
}
