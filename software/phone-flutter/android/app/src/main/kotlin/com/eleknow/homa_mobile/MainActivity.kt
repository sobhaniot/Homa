package com.eleknow.homa_mobile

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.google.firebase.messaging.FirebaseMessaging
import android.os.Build
import android.Manifest

class MainActivity : FlutterActivity() {
    // مسیر مستقیم برای بازکردن صفحهٔ دوربین از ابزار نصب و میان‌بر خود اپ.
    override fun getInitialRoute(): String? = intent.getStringExtra("route") ?: super.getInitialRoute()
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "homa/push")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "motionSoundState" -> result.success(MotionAlarmService.sounding)
                    "stopMotionSound" -> {
                        // فرمان ریست به رزبری ارسال نمی‌شود.
                        MotionAlarmService.stopSound(this)
                        result.success(null)
                    }
                    "state" -> result.success(HomaPush.state(this))
                    "registrationConfig" -> {
                        val data = call.arguments as? Map<*, *>
                        getSharedPreferences("homa_push", MODE_PRIVATE).edit()
                            .putString("installation", data?.get("installation") as? String ?: "")
                            .putString("server_url", data?.get("server_url") as? String ?: "").apply()
                        HomaTokenJob.schedule(this)
                        result.success(null)
                    }
                    "serverUrl" -> {
                        getSharedPreferences("homa_push", MODE_PRIVATE).edit().putString("server_url", call.arguments as? String ?: "").apply()
                        result.success(null)
                    }
                    "enable", "refreshToken" -> {
                        if (!HomaPush.configured(this)) result.error("config", "فایل تنظیمات Firebase در این نسخه موجود نیست", null)
                        else {
                            if (call.method == "enable" && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 340)
                            }
                            FirebaseMessaging.getInstance().isAutoInitEnabled = true
                            FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                                if (!task.isSuccessful) result.error("token", "دریافت توکن اعلان موفق نبود؛ اینترنت و Google Play services را بررسی کنید", null)
                                else {
                                    getSharedPreferences("homa_push", MODE_PRIVATE).edit().putBoolean("enabled", true).putString("token", task.result).apply()
                                    HomaTokenJob.schedule(this)
                                    result.success(HomaPush.state(this))
                                }
                            }
                        }
                    }
                    "disable" -> {
                        getSharedPreferences("homa_push", MODE_PRIVATE).edit().putBoolean("enabled", false).apply()
                        HomaTokenJob.cancel(this)
                        if (HomaPush.configured(this)) {
                            FirebaseMessaging.getInstance().isAutoInitEnabled = false
                            FirebaseMessaging.getInstance().deleteToken()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // تنظیمات خصوصی اپ گوشی؛ برنامهٔ تبلت مستقل باقی می‌ماند.
        val preferences = getSharedPreferences("homa_phone", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "homa/config")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> result.success(preferences.getString("settings", null))
                    "loadLayout" -> result.success(preferences.getString("layout", "{}"))
                    // فایل فقط از مسیر خصوصی USB می‌آید و بعد از ذخیره در Keystore مصرف می‌شود.
                    "loadControlPairing" -> {
                        val file = java.io.File(filesDir, "control-pairing.json")
                        result.success(if (file.exists() && file.length() < 4096) file.readText() else null)
                    }
                    "consumeControlPairing" -> {
                        java.io.File(filesDir, "control-pairing.json").delete()
                        result.success(null)
                    }
                    "saveLayout" -> {
                        val raw = call.arguments as? String
                        if (raw == null) result.error("invalid", "چیدمان نامعتبر", null)
                        else if (preferences.edit().putString("layout", raw).commit()) result.success(null)
                        else result.error("save", "ذخیرهٔ چیدمان ناموفق", null)
                    }
                    "save" -> {
                        val raw = call.arguments as? String
                        if (raw == null) result.error("invalid", "تنظیمات نامعتبر", null)
                        else if (preferences.edit().putString("settings", raw).commit()) result.success(null)
                        else result.error("save", "ذخیره ناموفق", null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
