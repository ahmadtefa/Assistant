package com.kayan.assistant

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import java.io.File
import java.io.FileOutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// A bell call has to land over whatever the secretary is doing, so it goes
/// out as a high-importance notification with a full-screen intent, and the
/// phone rings on the alarm stream until the call is answered.
class MainActivity : FlutterActivity() {
    private val channelName = "kayan.assistant/alerts"

    // A new id on purpose: a channel that was created without a sound keeps
    // that setting for ever, so changing the code alone would stay silent.
    private val callChannelId = "kayan_assistant_calls_v2"

    // A screen that goes out is its own notice: no full-screen call, and no
    // sound from the channel, because the ring comes from the ping pattern.
    private val screenChannelId = "kayan_assistant_screen_v1"

    private val pingRings = 4
    private val pingGapMs = 30_000L

    private var ring: MediaPlayer? = null
    private var volumeBeforeRinging: Int = -1

    // A message rings four times, half a minute apart, and stops as soon as
    // the program is opened. One short beep is easy to miss across an office.
    private val pingHandler = Handler(Looper.getMainLooper())
    private var pingRingsLeft = 0
    private var pingTask: Runnable? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createCallChannel()
        createScreenChannel()
        askForNotificationPermission()
        startKeepAlive()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerPermissionsChannel(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "callAlert" -> {
                        val id = call.argument<Int>("id") ?: 1
                        val title = call.argument<String>("title") ?: "استدعاء"
                        val body = call.argument<String>("body") ?: ""
                        showCall(id, title, body)
                        startRinging()
                        result.success(null)
                    }
                    "cancel" -> {
                        val id = call.argument<Int>("id") ?: 1
                        val manager =
                            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        manager.cancel(id)
                        stopRinging()
                        stopPingRing()
                        result.success(null)
                    }
                    "messagePing" -> {
                        startPingRing()
                        result.success(null)
                    }
                    "notify" -> {
                        val id = call.argument<Int>("id") ?: 7301
                        val title = call.argument<String>("title") ?: ""
                        val body = call.argument<String>("body") ?: ""
                        showScreen(id, title, body)
                        result.success(null)
                    }
                    "clear" -> {
                        val id = call.argument<Int>("id") ?: 7301
                        val manager =
                            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        manager.cancel(id)
                        result.success(null)
                    }
                    "keepAlive" -> {
                        startKeepAlive()
                        result.success(null)
                    }
                    "heicToJpeg" -> {
                        val input = call.argument<String>("in")
                        val output = call.argument<String>("out")
                        if (input == null || output == null) {
                            result.success(false)
                        } else {
                            result.success(heicToJpeg(input, output))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Writes a JPEG copy of an iPhone picture.
    ///
    /// Android 9 and later can read HEIC through the system decoder, so the
    /// show can keep a copy every program can draw. Older phones cannot, and
    /// the answer is false so the caller sends the original and says why
    /// instead of showing an empty box.
    private fun heicToJpeg(input: String, output: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return try {
            val source = ImageDecoder.createSource(File(input))
            val bitmap = ImageDecoder.decodeBitmap(source)
            FileOutputStream(output).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 92, out)
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    /// The phone's own settings that the bell depends on. Each one is a
    /// setting the owner must allow, so the program asks and then reads back
    /// the real state instead of guessing.
    private fun registerPermissionsChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kayan/permissions")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(permissionsStatus())
                    "askNotifications" -> {
                        askForNotificationPermission()
                        result.success(null)
                    }
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "openFullScreenSettings" -> {
                        openFullScreenSettings()
                        result.success(null)
                    }
                    "askBattery" -> {
                        askBatteryExemption()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Keeps the program running after the screen goes dark, so a message
    /// still arrives and still rings.
    private fun startKeepAlive() {
        try {
            val intent = Intent(this, KeepAliveService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (_: Exception) {
        }
    }

    private fun permissionsStatus(): Map<String, Boolean> {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notifications = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            manager.areNotificationsEnabled()
        } else {
            true
        }
        val fullScreen = if (Build.VERSION.SDK_INT >= 34) {
            try {
                manager.canUseFullScreenIntent()
            } catch (_: Exception) {
                true
            }
        } else {
            true
        }
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        val battery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            power.isIgnoringBatteryOptimizations(packageName)
        } else {
            true
        }
        return mapOf(
            "notifications" to notifications,
            "fullScreen" to fullScreen,
            "battery" to battery,
        )
    }

    private fun openNotificationSettings() {
        try {
            startActivity(
                Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
        }
    }

    private fun openFullScreenSettings() {
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                startActivity(
                    Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT)
                        .setData(Uri.parse("package:" + packageName))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                return
            } catch (_: Exception) {
            }
        }
        openNotificationSettings()
    }

    @SuppressLint("BatteryLife")
    private fun askBatteryExemption() {
        try {
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                !power.isIgnoringBatteryOptimizations(packageName)
            ) {
                startActivity(
                    Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        .setData(Uri.parse("package:" + packageName))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                return
            }
        } catch (_: Exception) {
        }
        try {
            startActivity(
                Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
        }
    }

    private fun createCallChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            callChannelId,
            "استدعاءات المديرين",
            NotificationManager.IMPORTANCE_HIGH,
        )
        channel.description = "تنبيه لما مدير يستدعي السكرتاريا"
        // The alarm stream, not the media or notification stream: it is the
        // one that is still loud when the phone is on vibrate.
        val sound: Uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        channel.setSound(sound, attributes)
        channel.enableVibration(true)
        channel.vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
        channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        manager.createNotificationChannel(channel)
    }

    /// Rings until the call is answered, on the alarm stream, so it is heard
    /// while the program is in the background or the phone is on vibrate.
    private fun startRinging() {
        stopRinging()
        try {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            volumeBeforeRinging = audio.getStreamVolume(AudioManager.STREAM_ALARM)
            audio.setStreamVolume(
                AudioManager.STREAM_ALARM,
                (max * 0.9).toInt(),
                0,
            )
            val uri: Uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: return
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            player.setDataSource(this, uri)
            player.isLooping = true
            player.prepare()
            player.start()
            ring = player
        } catch (_: Exception) {
            // A phone with no alarm tone still gets the notification and the
            // vibration; silence must not crash the call.
        }
    }

    private fun stopRinging() {
        val player = ring
        ring = null
        try {
            player?.stop()
            player?.release()
        } catch (_: Exception) {
        }
        if (volumeBeforeRinging >= 0) {
            try {
                val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                audio.setStreamVolume(
                    AudioManager.STREAM_ALARM,
                    volumeBeforeRinging,
                    0,
                )
            } catch (_: Exception) {
            }
            volumeBeforeRinging = -1
        }
    }

    /// The short sound a message makes when it lands here.
    ///
    /// Three quick beeps on the alarm stream, not one soft one on the
    /// notification stream: the office is loud and the phone often sits on a
    /// desk with the notification volume turned down. The alarm stream keeps
    /// its own volume, which the bell already asks to be raised.
    /// Rings the message tone four times, half a minute apart. The stream is
    /// the alarm stream, so a phone on silent still rings: a message nobody
    /// hears is a message that did not arrive.
    private fun startPingRing() {
        stopPingRing()
        pingRingsLeft = pingRings
        val task = object : Runnable {
            override fun run() {
                if (pingRingsLeft <= 0) return
                pingRingsLeft--
                ping()
                if (pingRingsLeft > 0) pingHandler.postDelayed(this, pingGapMs)
            }
        }
        pingTask = task
        pingHandler.post(task)
    }

    private fun stopPingRing() {
        pingTask?.let { pingHandler.removeCallbacks(it) }
        pingTask = null
        pingRingsLeft = 0
    }

    override fun onResume() {
        super.onResume()
        // Opening the program is opening the notification: the ring has done
        // its job and must not keep going.
        stopPingRing()
    }

    private fun ping() {
        Thread {
            val tone = try {
                ToneGenerator(AudioManager.STREAM_ALARM, 100)
            } catch (_: Exception) {
                null
            } ?: return@Thread
            try {
                repeat(3) {
                    tone.startTone(ToneGenerator.TONE_CDMA_HIGH_L, 110)
                    Thread.sleep(140)
                }
                Thread.sleep(150)
            } catch (_: Exception) {
            } finally {
                tone.release()
            }
        }.start()
    }

    private fun askForNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7001)
        }
    }

    private fun createScreenChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            screenChannelId,
            "شاشات العرض",
            NotificationManager.IMPORTANCE_HIGH,
        )
        channel.description = "إشعار لما شاشة عرض تقع أو ترجع"
        // Silent on purpose: the ring is the ping pattern, which already goes
        // out on the alarm stream.
        channel.setSound(null, null)
        channel.enableVibration(true)
        channel.vibrationPattern = longArrayOf(0, 400, 200, 400)
        channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        manager.createNotificationChannel(channel)
    }

    /// A notice about a screen: it stays in the list until it is opened, and
    /// opening it brings the program up.
    private fun showScreen(id: Int, title: String, body: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val pending = PendingIntent.getActivity(
            this,
            id,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP,
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, screenChannelId)
        } else {
            Notification.Builder(this)
        }
        builder
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(R.drawable.ic_stat_call)
            .setAutoCancel(true)
            .setPriority(Notification.PRIORITY_HIGH)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(pending)
        manager.notify(id, builder.build())
    }

    private fun showCall(id: Int, title: String, body: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("fromCallAlert", true)
        }
        val pending = PendingIntent.getActivity(
            this,
            id,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, callChannelId)
        } else {
            Notification.Builder(this)
        }
        builder
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(R.drawable.ic_stat_call)
            .setAutoCancel(true)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_CALL)
            .setPriority(Notification.PRIORITY_MAX)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(pending)
            .setFullScreenIntent(pending, true)
        manager.notify(id, builder.build())
    }

    override fun onDestroy() {
        stopRinging()
        super.onDestroy()
    }
}
