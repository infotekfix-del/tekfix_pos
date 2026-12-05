package com.example.tekfix_pos

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Runs in the background (even when the app is closed), about once an hour
 * when the phone is online. Reads the latest public TekFix release on GitHub
 * and, when it is newer than the installed app and has an APK, shows a
 * notification once per version. Tapping it opens the app, which then
 * forces the update (ForcedUpdateGate).
 */
class UpdateCheckWorker(context: Context, params: WorkerParameters) :
    Worker(context, params) {

    override fun doWork(): Result {
        return try {
            val (latest, apkUrl) = fetchLatestWithApk() ?: return Result.success()
            val installed = installedVersion(applicationContext)
            if (isNewer(latest, installed)) {
                // Download in the background now, so opening the app only installs.
                try { ApkDownloader.start(applicationContext, apkUrl, latest) } catch (e: Exception) {}
                notifyOnce(applicationContext, latest)
            }
            Result.success()
        } catch (e: Exception) {
            Result.success() // try again next period; never crash
        }
    }

    private fun fetchLatestWithApk(): Pair<String, String>? {
        val conn = URL(LATEST_API).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 10000
            conn.readTimeout = 10000
            conn.setRequestProperty("Accept", "application/vnd.github+json")
            conn.setRequestProperty("User-Agent", "TekFix-App")
            if (conn.responseCode != 200) return null
            val json = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            if (json.optBoolean("draft") || json.optBoolean("prerelease")) return null
            val assets = json.optJSONArray("assets") ?: return null
            var apkUrl: String? = null
            for (i in 0 until assets.length()) {
                val a = assets.getJSONObject(i)
                val url = a.optString("browser_download_url")
                if (a.optString("name").lowercase().endsWith(".apk") &&
                    url.startsWith("https://github.com/infotekfix-del/tekfix_pos/")
                ) apkUrl = url
            }
            val version = json.optString("tag_name").removePrefix("v").trim()
            if (apkUrl == null || version.isEmpty()) return null
            return Pair(version, apkUrl)
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        private const val LATEST_API =
            "https://api.github.com/repos/infotekfix-del/tekfix_pos/releases/latest"
        private const val CHANNEL_ID = "tekfix_app_updates"
        private const val WORK_NAME = "tekfix_update_check"
        private const val PREFS = "tekfix_update_check"
        private const val KEY_NOTIFIED = "notified_version"
        private const val NOTIFICATION_ID = 4711

        /** Schedules the hourly check (kept if already scheduled). */
        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<UpdateCheckWorker>(1, TimeUnit.HOURS)
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build()
                )
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, request
            )
        }

        fun installedVersion(context: Context): String {
            return try {
                val info = context.packageManager.getPackageInfo(context.packageName, 0)
                (info.versionName ?: "0").substringBefore("-")
            } catch (e: Exception) {
                "0"
            }
        }

        /** "1.0.35" > "1.0.34" (numeric parts). */
        fun isNewer(remote: String, current: String): Boolean {
            val r = remote.split(".").map { it.toIntOrNull() ?: 0 }
            val c = current.split(".").map { it.toIntOrNull() ?: 0 }
            for (i in 0 until maxOf(r.size, c.size)) {
                val a = r.getOrElse(i) { 0 }
                val b = c.getOrElse(i) { 0 }
                if (a != b) return a > b
            }
            return false
        }

        private fun notifyOnce(context: Context, version: String) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (prefs.getString(KEY_NOTIFIED, "") == version) return
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) return

            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "App updates",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply { description = "New TekFix version available" }
                )
            }
            val open = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context, 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val n = NotificationCompat.Builder(context, CHANNEL_ID)
                // Plain system icon: always shows correctly in the status bar.
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle("TekFix പുതിയ അപ്ഡേറ്റ് v$version")
                .setContentText("ബാക്ക്ഗ്രൗണ്ടിൽ ഡൗൺലോഡ് ചെയ്യുന്നു; കഴിഞ്ഞാൽ ടാപ്പ് ചെയ്ത് ഇൻസ്റ്റാൾ ചെയ്യുക (Downloading in background)")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(pending)
                .build()
            NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, n)
            prefs.edit().putString(KEY_NOTIFIED, version).apply()
        }
    }
}
