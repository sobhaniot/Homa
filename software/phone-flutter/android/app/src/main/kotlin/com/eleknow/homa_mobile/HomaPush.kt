package com.eleknow.homa_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.graphics.BitmapFactory
import android.util.Base64
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.util.UUID

object HomaPush {
    const val CHANNEL = "homa_alerts"
    @Suppress("DEPRECATION")
    fun showFallback(context: Context, body: String) {
        createChannel(context)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL) else Notification.Builder(context)
        val notification = builder.setSmallIcon(R.drawable.homa_notification).setContentTitle("دزدگیر هما")
            .setContentText(body).setCategory(Notification.CATEGORY_ALARM).setAutoCancel(true).build()
        context.getSystemService(NotificationManager::class.java).notify(902, notification)
    }
    fun createChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(CHANNEL, "هشدارهای هما", NotificationManager.IMPORTANCE_HIGH)
            channel.description = "اعلان ماژول‌ها و پیام آزمایشی هما"
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }
    fun configured(context: Context) = FirebaseApp.getApps(context).isNotEmpty()
    fun state(context: Context): Map<String, Any> {
        val prefs = context.getSharedPreferences("homa_push", Context.MODE_PRIVATE)
        if (!prefs.contains("device_id")) {
            prefs.edit().putString("device_id", UUID.randomUUID().toString())
                .putString("secret", UUID.randomUUID().toString() + UUID.randomUUID().toString()).commit()
        }
        val granted = Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        return mapOf("configured" to configured(context), "enabled" to prefs.getBoolean("enabled", false),
            "permission" to (granted && context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()),
            "device_id" to prefs.getString("device_id", "")!!,
            "device_secret" to prefs.getString("secret", "")!!,
            "token" to prefs.getString("token", "")!!,
            "server_url" to prefs.getString("server_url", "")!!)
    }
    @Suppress("DEPRECATION")
    fun show(context: Context, message: RemoteMessage) {
        val prefs = context.getSharedPreferences("homa_push", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("enabled", false)) return
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        if (message.data["module_id"] == "system-motion" && message.data["silent"] != "1") {
            MotionAlarmService.start(context, message.data["body"] ?: "حرکت تشخیص داده شد",
                message.data["image"])
            return
        }
        createChannel(context)
        val silent = message.data["silent"] == "1"
        val photoChannel = "homa_motion_photos"
        if (silent && Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(photoChannel, "تصاویر حرکت", NotificationManager.IMPORTANCE_LOW)
            channel.setSound(null, null)
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val event = message.data["event_id"] ?: message.messageId ?: return
        val title = message.notification?.title ?: message.data["title"] ?: "هشدار هما"
        val body = message.notification?.body ?: message.data["body"] ?: "هشدار تازه دریافت شد"
        val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("notification_module", message.data["module_id"] ?: "")
        if (message.data["module_id"] == "system-motion") intent.putExtra("route", "/motion")
        val pending = PendingIntent.getActivity(context, event.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, if (silent) photoChannel else CHANNEL) else Notification.Builder(context)
        builder.setStyle(Notification.BigTextStyle().bigText(body))
        val encoded = message.data["image"]
        if (encoded != null && encoded.length <= 3100) {
            try {
                val bytes = Base64.decode(encoded, Base64.DEFAULT)
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bitmap != null) builder.setStyle(Notification.BigPictureStyle().bigPicture(bitmap))
            } catch (_: Exception) { }
        }
        if (silent) builder.setSound(null).setDefaults(0)
        val notification = builder.setSmallIcon(R.drawable.homa_notification).setContentTitle(title)
            .setContentText(body)
            .setContentIntent(pending).setAutoCancel(true).setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PRIVATE).build()
        // تکرار همان event، اعلان قبلی را به‌روز می‌کند و اعلان جدید روی هم نمی‌سازد.
        context.getSystemService(NotificationManager::class.java).notify(event, 1, notification)
    }
}

class HomaMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        // چرخش توکن ذخیره و تازه‌سازی HTTPS داخلی به زمان‌بند سیستم سپرده می‌شود.
        getSharedPreferences("homa_push", MODE_PRIVATE).edit().putString("token", token).apply()
        HomaTokenJob.schedule(this)
    }
    override fun onMessageReceived(message: RemoteMessage) = HomaPush.show(this, message)
}
