// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Developing goes on with the screen locked and in another app (the owner's decision of 12.12.2026): a
// foreground service holds the app's process and the CPU (a partial wake lock) while a run is under way, with a
// notification “Developing: 3 of 12” and “Stop”, which stops after the frame in the developer. The developing
// itself stays in the app's Dart (lib/ui/platform/develop_service.dart drives this); were the app's screen closed
// for good (swiped away), the run ends with it.
//
// Its type: mediaProcessing on Android 15+ (made for work on photos and videos); dataSync on Android 10 to 14,
// where there is no mediaProcessing and dataSync has no time limit. Android 15+ lets either run 6 hours in 24
// (counted again once the app is opened): past them onTimeout asks the run to stop after the frame in the
// developer, says why in a notification of its own, and the service stops at once, as Android requires (it
// would otherwise end the app).
package dev.mfilm.mfilm_enlarger

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class DevelopService : Service() {
    companion object {
        const val CHANNEL_ID = "develop"
        const val NOTE_ID = 4720
        const val ACTION_STOP = "dev.mfilm.mfilm_enlarger.STOP_AFTER_FRAME"
        const val EXTRA_REASON = "reason"            // "timeout": Android's time for the service is up
        const val TIMEOUT_NOTE_ID = 4722
    }

    private var wake: PowerManager.WakeLock? = null
    private var title = ""
    private var timeoutText = ""                     // the page's words for onTimeout's notification

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        title = intent?.getStringExtra("title") ?: ""
        intent?.getStringExtra("timeout")?.let { timeoutText = it }
        val text = intent?.getStringExtra("text") ?: ""
        val stop = intent?.getStringExtra("stop") ?: ""
        val done = intent?.getIntExtra("done", 0) ?: 0
        val total = intent?.getIntExtra("total", 0) ?: 0
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL_ID, intent?.getStringExtra("channel") ?: title, NotificationManager.IMPORTANCE_LOW))
        }
        val flagsPi = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let { PendingIntent.getActivity(this, 0, it, flagsPi) }
        val stopPi = PendingIntent.getBroadcast(this, 1, Intent(ACTION_STOP).setPackage(packageName), flagsPi)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        b.setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(total, done, total == 0)
        if (open != null) b.setContentIntent(open)
        if (stop.isNotEmpty()) {
            @Suppress("DEPRECATION")
            b.addAction(Notification.Action.Builder(0, stop, stopPi).build())
        }
        val n = b.build()
        when {
            Build.VERSION.SDK_INT >= 35 -> startForeground(NOTE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING)
            Build.VERSION.SDK_INT >= 29 -> startForeground(NOTE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            else -> startForeground(NOTE_ID, n)
        }
        if (wake == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Enlarger:develop").apply { acquire(6 * 60 * 60 * 1000L) }
        }
        return START_NOT_STICKY
    }

    /** Android 15+: the 6 hours in 24 are up. The run is asked to stop after the frame in the developer (as
     *  “Stop” does), a notification says why, and the service stops now: Android gives it only seconds. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        sendBroadcast(Intent(ACTION_STOP).setPackage(packageName).putExtra(EXTRA_REASON, "timeout"))
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (timeoutText.isNotEmpty() && Build.VERSION.SDK_INT >= 26) {
            val flagsPi = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val open = packageManager.getLaunchIntentForPackage(packageName)?.let { PendingIntent.getActivity(this, 0, it, flagsPi) }
            val b = Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(timeoutText)
                .setStyle(Notification.BigTextStyle().bigText(timeoutText))
                .setAutoCancel(true)
            if (open != null) b.setContentIntent(open)
            runCatching { nm.notify(TIMEOUT_NOTE_ID, b.build()) }
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        super.onDestroy()
    }
}

/** lib/ui/platform/develop_service.dart: start / update / stop the service; “Stop” in the notification comes back
 *  as "stop". */
class DevelopChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val ctx: Context = activity.applicationContext
    private val channel = MethodChannel(messenger, "mfilm/develop")
    private var running = false
    private var asked = false
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            // “Stop” in the notification, or the service's time is up ("timeout": it has stopped itself)
            val reason = i.getStringExtra(DevelopService.EXTRA_REASON)
            if (reason == "timeout") running = false
            channel.invokeMethod("stop", reason?.let { mapOf("reason" to it) })
        }
    }

    init {
        val filter = IntentFilter(DevelopService.ACTION_STOP)
        if (Build.VERSION.SDK_INT >= 33) ctx.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            ctx.registerReceiver(receiver, filter)
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    // Android 13+: the notification needs the user's yes, asked once; the service runs either way
                    if (!asked && Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        asked = true
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4721)
                    }
                    val i = Intent(ctx, DevelopService::class.java).apply {
                        putExtra("title", call.argument<String>("title"))
                        putExtra("text", call.argument<String>("text"))
                        putExtra("stop", call.argument<String>("stop"))
                        putExtra("channel", call.argument<String>("channel"))
                        putExtra("done", call.argument<Int>("done") ?: 0)
                        putExtra("total", call.argument<Int>("total") ?: 0)
                        call.argument<String>("timeout")?.let { putExtra("timeout", it) }
                    }
                    try {
                        if (!running && Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
                        running = true
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stop" -> {
                    if (running) ctx.stopService(Intent(ctx, DevelopService::class.java))
                    running = false
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        runCatching { ctx.unregisterReceiver(receiver) }
        if (running) ctx.stopService(Intent(ctx, DevelopService::class.java))
        running = false
    }
}
