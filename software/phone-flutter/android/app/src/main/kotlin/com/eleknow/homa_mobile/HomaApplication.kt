package com.eleknow.homa_mobile

import android.app.Application
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import org.json.JSONObject

class HomaApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        HomaPush.createChannel(this)
        // نبود فایل حساب نباید اجرای خانه، دوربین یا MQTT را مختل کند.
        try {
            val raw = assets.open("google-services.json").bufferedReader().use { it.readText() }
            val config = JSONObject(raw)
            val clients = config.getJSONArray("client")
            var client: JSONObject? = null
            for (index in 0 until clients.length()) {
                val item = clients.getJSONObject(index)
                if (item.getJSONObject("client_info").getJSONObject("android_client_info")
                        .getString("package_name") == packageName) client = item
            }
            val selected = client ?: return
            val project = config.getJSONObject("project_info")
            val options = FirebaseOptions.Builder()
                .setApplicationId(selected.getJSONObject("client_info").getString("mobilesdk_app_id"))
                .setApiKey(selected.getJSONArray("api_key").getJSONObject(0).getString("current_key"))
                .setProjectId(project.getString("project_id"))
                .setGcmSenderId(project.getString("project_number"))
                .build()
            FirebaseApp.initializeApp(this, options)
            FirebaseMessaging.getInstance().isAutoInitEnabled =
                getSharedPreferences("homa_push", MODE_PRIVATE).getBoolean("enabled", false)
            HomaTokenJob.schedule(this)
        } catch (_: Exception) {
            // تنظیمات ناموجود/نامعتبر فقط وضعیت اعلان را غیرفعال می‌کند؛ محتوای کلید چاپ نمی‌شود.
        }
    }
}
