package com.rofin.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings

/// Restores the floating assistant bubble after reboot or an app update when
/// the user had it enabled and still grants overlay access.
class FloatingAssistantBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        if (!FloatingAssistantService.isEnabledPreference(context)) {
            return
        }
        if (!Settings.canDrawOverlays(context)) {
            return
        }
        try {
            val serviceIntent = Intent(context, FloatingAssistantService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
        } catch (_: Exception) {
            // System may restrict background FGS starts on newer Android
            // versions; the bubble will return next time Rofin is opened.
        }
    }
}
