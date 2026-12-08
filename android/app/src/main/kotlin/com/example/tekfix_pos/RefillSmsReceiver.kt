package com.example.tekfix_pos

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Telephony
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Keeps distributor wallet-refill SMS (Airtel / Jio / Vi senders only) in a
 * small queue until TekFix uploads them, and shows a notification. Works with
 * the app closed. SMS from any other sender is never read further or stored.
 */
class RefillSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val parts = try { Telephony.Sms.Intents.getMessagesFromIntent(intent) } catch (e: Exception) { null } ?: return
        // One SMS can arrive in several parts: join them per sender.
        val bySender = LinkedHashMap<String, StringBuilder>()
        var at = System.currentTimeMillis()
        for (p in parts) {
            val from = p?.displayOriginatingAddress ?: continue
            bySender.getOrPut(from) { StringBuilder() }.append(p.displayMessageBody ?: "")
            at = p.timestampMillis
        }
        for ((sender, body) in bySender) {
            if (!isWatched(sender)) continue
            enqueue(context, sender, body.toString(), at)
            notify(context, sender)
        }
    }

    companion object {
        private const val PREFS = "tekfix_refill_sms"
        private const val KEY_QUEUE = "queue"
        private const val CHANNEL_ID = "tekfix_refill_sms"
        private val SENDERS = listOf("AIRTEL", "JIONET", "VICARE")

        fun isWatched(sender: String) = SENDERS.any { sender.uppercase().contains(it) }

        @Synchronized
        private fun enqueue(ctx: Context, sender: String, body: String, at: Long) {
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val q = try { JSONArray(prefs.getString(KEY_QUEUE, "[]")) } catch (e: Exception) { JSONArray() }
            if (q.length() >= 200) return // shortcut: drop beyond 200 unsent; app drains on every open
            q.put(JSONObject().put("sender", sender).put("body", body).put("receivedAt", at))
            prefs.edit().putString(KEY_QUEUE, q.toString()).apply()
        }

        /** Returns queued SMS (sender, body, receivedAt). The app removes them after upload. */
        @Synchronized
        fun peek(ctx: Context): List<Map<String, Any>> {
            val q = try {
                JSONArray(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_QUEUE, "[]"))
            } catch (e: Exception) { JSONArray() }
            return (0 until q.length()).map {
                val o = q.getJSONObject(it)
                mapOf("sender" to o.optString("sender"), "body" to o.optString("body"), "receivedAt" to o.optLong("receivedAt"))
            }
        }

        /** Drops the first [count] entries (the ones just uploaded). */
        @Synchronized
        fun remove(ctx: Context, count: Int) {
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val q = try { JSONArray(prefs.getString(KEY_QUEUE, "[]")) } catch (e: Exception) { JSONArray() }
            val left = JSONArray()
            for (i in count until q.length()) left.put(q.get(i))
            prefs.edit().putString(KEY_QUEUE, left.toString()).apply()
        }

        fun hasPermission(ctx: Context) =
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED &&
                ContextCompat.checkSelfPermission(ctx, Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

        /**
         * Backup for phones that stop the receiver in the background: refill
         * SMS (watched senders only) already in the inbox since [sinceMs].
         */
        fun readInbox(ctx: Context, sinceMs: Long): List<Map<String, Any>> {
            if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.READ_SMS) != PackageManager.PERMISSION_GRANTED) return emptyList()
            val out = mutableListOf<Map<String, Any>>()
            ctx.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
                "${Telephony.Sms.DATE} > ?", arrayOf(sinceMs.toString()),
                "${Telephony.Sms.DATE} ASC"
            )?.use { c ->
                while (c.moveToNext()) {
                    val sender = c.getString(0) ?: continue
                    if (!isWatched(sender)) continue
                    out.add(mapOf("sender" to sender, "body" to (c.getString(1) ?: ""), "receivedAt" to c.getLong(2)))
                }
            }
            return out
        }

        private fun notify(ctx: Context, sender: String) {
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) return
            if (Build.VERSION.SDK_INT >= 26) {
                (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Wallet refills", NotificationManager.IMPORTANCE_HIGH)
                        .apply { description = "Distributor refill SMS waiting for confirmation" }
                )
            }
            val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName) ?: return
            val pending = PendingIntent.getActivity(
                ctx, 7, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val op = when {
                sender.uppercase().contains("JIONET") -> "Jio"
                sender.uppercase().contains("VICARE") -> "Vi"
                else -> "Airtel"
            }
            val n = NotificationCompat.Builder(ctx, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_notify_more)
                .setContentTitle("$op wallet refill SMS ലഭിച്ചു")
                .setContentText("TekFix തുറന്ന് Confirm ✓ ചെയ്യുക (Open TekFix to confirm)")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(pending)
                .build()
            try { NotificationManagerCompat.from(ctx).notify(7401, n) } catch (e: SecurityException) {}
        }
    }
}
