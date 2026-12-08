package com.kayan.assistant

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

/// Keeps the office program alive after the screen is locked or the program is
/// pushed to the background.
///
/// The connection to the secretary and the sound of a message live in the
/// program itself, so what this service does is keep that program running: it
/// holds the process with one quiet notification that says so, and Android
/// brings it back if it is killed for memory. Without it the system stops the
/// program the moment the screen goes dark, and a message lands nowhere.
class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "كيان شغال",
                NotificationManager.IMPORTANCE_LOW
            )
            channel.description = "سطر صغير بيقول إن البرنامج بيستقبل رسايل الشركة."
            channel.setShowBadge(false)
            channel.setSound(null, null)
            manager.createNotificationChannel(channel)
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val note: Notification = Notification.Builder(this, channelId)
            .setContentTitle("كيان شغال")
            .setContentText("بيستقبل رسايل الشركة ويطنّ")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(open)
            .setOngoing(true)
            .setShowWhen(false)
            .build()
        startForeground(keepAliveId, note)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int =
        START_STICKY

    companion object {
        const val channelId = "kayan_assistant_alive_v1"
        const val keepAliveId = 9001
    }
}
