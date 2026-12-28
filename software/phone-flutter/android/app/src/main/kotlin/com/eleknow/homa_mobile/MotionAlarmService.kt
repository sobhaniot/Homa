package com.eleknow.homa_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.graphics.BitmapFactory
import android.util.Base64
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/** هشدار صوتی محلی؛ توقف صدا وضعیت نگهبانی رزبری را تغییر نمی‌دهد. */
class MotionAlarmService : Service() {
    private var player: MediaPlayer? = null
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { stopSelf() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") { stopSelf(); return START_NOT_STICKY }
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "هشدار دزدگیر", NotificationManager.IMPORTANCE_HIGH)
            channel.setSound(null, null)
            manager.createNotificationChannel(channel)
        }
        val stop = PendingIntent.getService(this, 91, Intent(this, MotionAlarmService::class.java).setAction("stop"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, 92, Intent(this, MainActivity::class.java)
            .putExtra("route", "/motion"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        // تصویر کوچک از اعلان FCM می‌آید؛ ورودی نامعتبر نباید سرویس صوتی را متوقف کند.
        val encoded = intent?.getStringExtra("image")
        if (encoded != null && encoded.length <= 3100) {
            try {
                val bytes = Base64.decode(encoded, Base64.DEFAULT)
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bitmap != null) builder.setStyle(Notification.BigPictureStyle().bigPicture(bitmap))
            } catch (_: Exception) { }
        }
        val notification = builder.setSmallIcon(R.drawable.homa_notification)
            .setContentTitle("دزدگیر هما").setContentText(intent?.getStringExtra("body") ?: "حرکت تشخیص داده شد")
            .setCategory(Notification.CATEGORY_ALARM).setContentIntent(open)
            .addAction(android.R.drawable.ic_media_pause, "توقف هشدار", stop).setOngoing(true).build()
        startForeground(901, notification)
        if (player == null) {
            try {
                player = MediaPlayer().apply {
                    setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    setDataSource(this@MotionAlarmService, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM))
                    isLooping = true
                    prepare()
                    start()
                }
            } catch (_: Exception) { player?.release(); player = null }
        }
        sounding = player?.isPlaying == true
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, 60000)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        // توقف صدا فقط وضعیت محلی گوشی را تغییر می‌دهد؛ دزدگیر رزبری فعال می‌ماند.
        sounding = false
        handler.removeCallbacks(timeout)
        player?.release(); player = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    companion object {
        @Volatile var sounding = false
            private set
        private const val CHANNEL = "homa_motion_alarm"
        fun stopSound(context: Context) {
            context.stopService(Intent(context, MotionAlarmService::class.java))
        }
        fun start(context: Context, body: String, image: String? = null) {
            val intent = Intent(context, MotionAlarmService::class.java).putExtra("body", body)
                .putExtra("image", image)
            try {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (_: Exception) {
                HomaPush.showFallback(context, body)
            }
        }
    }
}
