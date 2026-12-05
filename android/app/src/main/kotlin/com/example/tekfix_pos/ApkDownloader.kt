package com.example.tekfix_pos

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/**
 * Downloads the update APK with Android's DownloadManager: it keeps going with
 * the screen off or the app closed, resumes after a network drop, shows its
 * own progress / "completed" notification, and is started only once per
 * version (opening the app again re-attaches instead of starting over).
 */
object ApkDownloader {
    private const val PREFS = "tekfix_apk_download"
    private const val KEY_ID = "id"
    private const val KEY_VERSION = "version"
    private const val APK_MIME = "application/vnd.android.package-archive"
    private const val TRUSTED_PREFIX = "https://github.com/infotekfix-del/tekfix_pos/"

    private fun dir(ctx: Context): File =
        ctx.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: ctx.filesDir

    private fun fileFor(ctx: Context, version: String) =
        File(dir(ctx), "tekfix_${version.replace(Regex("[^0-9A-Za-z.]"), "")}.apk")

    private fun dm(ctx: Context) = ctx.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager

    /** Starts (or re-attaches to) the download of [version]. */
    fun start(ctx: Context, url: String, version: String): Map<String, Any> {
        if (!url.startsWith(TRUSTED_PREFIX)) return mapOf("status" to "failed", "reason" to "untrusted url")
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getString(KEY_VERSION, "") == version) {
            val s = query(ctx)
            if (s["status"] != "failed" && s["status"] != "none") return s
        }
        // A new version (or a failed try): drop old files and the old download.
        val oldId = prefs.getLong(KEY_ID, -1L)
        if (oldId >= 0) try { dm(ctx).remove(oldId) } catch (e: Exception) {}
        dir(ctx).listFiles()?.filter { it.name.startsWith("tekfix_") && it.name.endsWith(".apk") }
            ?.forEach { it.delete() }

        val target = fileFor(ctx, version)
        val req = DownloadManager.Request(Uri.parse(url))
            .setTitle("TekFix update v$version")
            .setDescription("ഡൗൺലോഡ് ചെയ്യുന്നു (Downloading update)")
            .setMimeType(APK_MIME)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalFilesDir(ctx, Environment.DIRECTORY_DOWNLOADS, target.name)
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(true)
        val id = dm(ctx).enqueue(req)
        prefs.edit().putLong(KEY_ID, id).putString(KEY_VERSION, version).apply()
        return query(ctx)
    }

    /** status: none | running | paused | done | failed, progress 0..100. */
    fun query(ctx: Context): Map<String, Any> {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val id = prefs.getLong(KEY_ID, -1L)
        val version = prefs.getString(KEY_VERSION, "") ?: ""
        if (id < 0) return mapOf("status" to "none", "version" to version)
        dm(ctx).query(DownloadManager.Query().setFilterById(id)).use { c ->
            if (c == null || !c.moveToFirst()) return mapOf("status" to "none", "version" to version)
            val st = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val done = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val total = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val reason = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
            val progress = if (total > 0) ((done * 100) / total).toInt() else 0
            val status = when (st) {
                DownloadManager.STATUS_SUCCESSFUL ->
                    if (fileFor(ctx, version).length() > 0) "done" else "failed"
                DownloadManager.STATUS_FAILED -> "failed"
                DownloadManager.STATUS_PAUSED -> "paused" // waiting for network: resumes itself
                else -> "running"
            }
            return mapOf(
                "status" to status, "progress" to (if (status == "done") 100 else progress),
                "version" to version, "reason" to reason,
            )
        }
    }

    /**
     * Opens the system installer for the downloaded [version]. Returns
     * "started", "permission" (Settings opened for "Install unknown apps")
     * or "missing".
     */
    fun install(ctx: Context, version: String): String {
        val f = fileFor(ctx, version)
        if (!f.exists() || f.length() == 0L) return "missing"
        if (Build.VERSION.SDK_INT >= 26 && !ctx.packageManager.canRequestPackageInstalls()) {
            ctx.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            return "permission"
        }
        // Same FileProvider the manifest already declares (external_files path).
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.ota_update_provider", f)
        ctx.startActivity(
            Intent(Intent.ACTION_VIEW).setDataAndType(uri, APK_MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        return "started"
    }
}
