package com.kayan.assistant

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/// After the phone restarts, the office program is not running any more: the
/// connection to the secretary lives inside it, and only it can bring that
/// connection back. So this puts one line in the notifications that opens the
/// program with a press, instead of leaving the office thinking it is on.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "kayan_assistant_boot_v1"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "كيان بعد التشغيل",
                NotificationManager.IMPORTANCE_HIGH
            )
            channel.description = "سطر بيظهر بعد ما الموبايل يرستّر."
            manager.createNotificationChannel(channel)
        }
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val note: Notification = Notification.Builder(context, channelId)
            .setContentTitle("كيان مش شغال")
            .setContentText("اضغط لفتح البرنامج، عشان الرسايل ترجع توصلك وتطنّ")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        manager.notify(9002, note)
    }
}
