package com.eleknow.homa_mobile

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import com.google.firebase.messaging.FirebaseMessaging
import org.json.JSONObject
import java.net.URI
import java.security.KeyStore
import java.security.cert.CertificateFactory
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory
import java.util.concurrent.atomic.AtomicInteger

/** ثبت توکن با شبکهٔ آماده و تلاش مجدد سیستم؛ کلید و توکن فقط به HTTPS داخلی می‌روند. */
class HomaTokenJob : JobService() {
    @Volatile private var stopped = false
    @Volatile private var connection: HttpsURLConnection? = null
    private val generation = AtomicInteger()
    override fun onStartJob(params: JobParameters): Boolean {
        stopped = false
        val run = generation.incrementAndGet()
        fun current() = !stopped && generation.get() == run
        val prefs = getSharedPreferences("homa_push", MODE_PRIVATE)
        if (!prefs.getBoolean("enabled", false) || !HomaPush.configured(this)) return false
        FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
            if (!current()) return@addOnCompleteListener
            if (!task.isSuccessful) { jobFinished(params, true); return@addOnCompleteListener }
            Thread {
                var retry = false
                var opened: HttpsURLConnection? = null
                try {
                    if (!prefs.getBoolean("enabled", false) || !current()) return@Thread
                    val uri = URI(prefs.getString("server_url", "") ?: "")
                    val host = uri.host ?: throw IllegalArgumentException()
                    // نام دامنه به IP تبدیل نمی‌شود؛ فقط IP داخلیِ صریح پذیرفته می‌شود.
                    require(host.matches(Regex("[0-9.]+")))
                    val octets = host.split('.').map { it.toInt() }
                    require(octets.size == 4 && octets.all { it in 0..255 })
                    require(octets[0] == 10 || octets[0] == 127 ||
                        (octets[0] == 192 && octets[1] == 168) ||
                        (octets[0] == 172 && octets[1] in 16..31))
                    require(uri.scheme == "https" && uri.rawUserInfo == null && uri.rawQuery == null && uri.rawFragment == null)
                    val installation = prefs.getString("installation", "") ?: ""
                    require(installation.matches(Regex("[a-zA-Z0-9_-]{1,80}")))
                    val cert = assets.open("flutter_assets/assets/homa-push-ca.pem").use {
                        CertificateFactory.getInstance("X.509").generateCertificate(it)
                    }
                    val keys = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null); setCertificateEntry("homa", cert) }
                    val trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(keys) }
                    val tls = SSLContext.getInstance("TLS").apply { init(null, trust.trustManagers, null) }
                    val target = URI("https", null, host, uri.port, "/api/push/refresh", null, null)
                    val request = target.toURL().openConnection() as HttpsURLConnection
                    opened = request
                    connection = request
                    request.sslSocketFactory = tls.socketFactory
                    request.instanceFollowRedirects = false
                    request.connectTimeout = 8000; request.readTimeout = 10000
                    request.requestMethod = "POST"; request.doOutput = true
                    request.setRequestProperty("Content-Type", "application/json")
                    val data = JSONObject().put("installation", installation)
                        .put("device_id", prefs.getString("device_id", ""))
                        .put("device_secret", prefs.getString("secret", ""))
                        .put("token", task.result).toString().toByteArray(Charsets.UTF_8)
                    request.setFixedLengthStreamingMode(data.size)
                    if (!current() || !prefs.getBoolean("enabled", false)) return@Thread
                    request.outputStream.use { it.write(data) }
                    val code = request.responseCode
                    retry = code == 429 || code >= 500
                    if (code in 200..299) prefs.edit().putString("token", task.result).apply()
                } catch (_: Exception) {
                    // نبود شبکهٔ خانه نباید کار اپ را متوقف کند یا اعتبار را در لاگ بنویسد.
                    retry = true
                } finally {
                    opened?.disconnect()
                    if (connection === opened) connection = null
                    if (current()) jobFinished(params, retry && prefs.getBoolean("enabled", false))
                }
            }.start()
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        stopped = true; generation.incrementAndGet(); connection?.disconnect()
        return getSharedPreferences("homa_push", MODE_PRIVATE).getBoolean("enabled", false)
    }
    companion object {
        private const val ID = 34001
        fun schedule(context: Context) {
            val prefs = context.getSharedPreferences("homa_push", Context.MODE_PRIVATE)
            if (!prefs.getBoolean("enabled", false) || prefs.getString("installation", "").isNullOrEmpty() || prefs.getString("server_url", "").isNullOrEmpty()) return
            context.getSystemService(JobScheduler::class.java).schedule(JobInfo.Builder(ID, ComponentName(context, HomaTokenJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)
                .setBackoffCriteria(30000, JobInfo.BACKOFF_POLICY_EXPONENTIAL).build())
        }
        fun cancel(context: Context) { context.getSystemService(JobScheduler::class.java).cancel(ID) }
    }
}
