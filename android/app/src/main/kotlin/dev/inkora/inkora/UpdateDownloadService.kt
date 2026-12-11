package dev.inkora.inkora

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.text.NumberFormat

/**
 * What the app and the download service share. The service lives on after the
 * app's screens are gone, so the state sits in the process rather than in a
 * widget. The listener is whatever screen is currently watching.
 */
object UpdateDownload {
    @Volatile
    var last: Map<String, Any?> = mapOf("state" to "idle")
        private set

    @Volatile
    var listener: ((Map<String, Any?>) -> Unit)? = null

    fun publish(state: Map<String, Any?>) {
        last = state
        listener?.invoke(state)
    }
}

/**
 * Downloads the APK of a newer release while the app is in the background, with a
 * progress notification the user can cancel from. Only the GitHub build declares
 * this service and the permissions it needs (src/githubUpdates), so it is
 * unreachable in any other build.
 *
 * The file is fetched into `<target>.part`, resumed with a Range request when an
 * earlier attempt was cut, checked against the published SHA-256 and only then
 * renamed to its final name; a file that fails the check is deleted.
 */
class UpdateDownloadService : Service() {
    private class Spec(
        val url: String,
        val target: File,
        val sha256: String,
        val version: String,
        val size: Long,
        val texts: Map<String, String>,
    )

    private class Failure(val reason: String) : IOException(reason)

    @Volatile
    private var worker: Thread? = null

    @Volatile
    private var cancelled = false

    @Volatile
    private var connection: HttpURLConnection? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val spec = try {
                    specFrom(intent)
                } catch (error: Exception) {
                    // startForegroundService() promises a notification either way.
                    startInForeground(NotificationCompat.Builder(this, CHANNEL_PROGRESS).setSmallIcon(R.drawable.ic_stat_update).build())
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                createChannels(spec.texts)
                startInForeground(progressNotification(spec, 0, spec.size, false))
                // A second start while a download runs just joins it.
                if (worker?.isAlive != true) {
                    cancelled = false
                    worker = Thread({ run(spec) }, "inkora-update-download").also { it.start() }
                }
            }
            ACTION_CANCEL -> {
                cancelled = true
                connection?.disconnect()
                // Nothing to cancel when the service was started only for this.
                if (worker?.isAlive != true) stopSelf(startId)
            }
            else -> stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    /** Android 15 caps data-sync services; the download stops cleanly and can be resumed. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        cancelled = false
        connection?.disconnect()
        stopSelf(startId)
    }

    override fun onDestroy() {
        connection?.disconnect()
        super.onDestroy()
    }

    private fun startInForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(PROGRESS_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(PROGRESS_ID, notification)
        }
    }

    private fun specFrom(intent: Intent): Spec {
        val url = intent.getStringExtra("url")!!
        // Only the project's own GitHub release files are ever fetched.
        require(url.startsWith("https://github.com/")) { "Not a GitHub release URL." }
        val folder = File(cacheDir, "updates").canonicalFile
        val target = File(intent.getStringExtra("path")!!).canonicalFile
        require(target.parentFile == folder && target.name.endsWith(".apk")) { "Not an update file." }
        val bundle = intent.getBundleExtra("texts")!!
        return Spec(
            url = url,
            target = target,
            sha256 = intent.getStringExtra("sha256")!!.lowercase(),
            version = intent.getStringExtra("version")!!,
            size = intent.getLongExtra("size", -1),
            texts = bundle.keySet().associateWith { bundle.getString(it).orEmpty() },
        )
    }

    private fun run(spec: Spec) {
        val part = File(spec.target.path + ".part")
        notificationManager().cancel(RESULT_ID)
        try {
            transfer(spec, part)
            publish(spec, "verifying", "received" to part.length(), "total" to part.length())
            notify(PROGRESS_ID, progressNotification(spec, part.length(), part.length(), true))
            if (digest(part) != spec.sha256) {
                part.delete()
                throw Failure("verify")
            }
            if (!part.renameTo(spec.target)) throw Failure("network")
            publish(spec, "done", "path" to spec.target.path)
            notify(RESULT_ID, readyNotification(spec))
        } catch (error: Exception) {
            if (cancelled) {
                part.delete()
                publish(spec, "cancelled")
            } else {
                val reason = (error as? Failure)?.reason ?: "network"
                publish(spec, "failed", "error" to reason)
                notify(RESULT_ID, failedNotification(spec))
            }
        } finally {
            connection = null
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    /** Fetches the file into [part], continuing from what an earlier attempt left. */
    private fun transfer(spec: Spec, part: File) {
        for (attempt in 0..1) {
            var offset = if (part.isFile) part.length() else 0L
            val http = (URL(spec.url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 60_000
                setRequestProperty("User-Agent", "Inkora")
                setRequestProperty("Accept-Encoding", "identity")
                if (offset > 0) setRequestProperty("Range", "bytes=$offset-")
            }
            connection = http
            if (cancelled) throw Failure("cancelled")
            try {
                val code = http.responseCode
                if (code == 416 && attempt == 0) {
                    // The leftover is not a prefix of this file: start again.
                    part.delete()
                    continue
                }
                if (code != 200 && code != 206) throw Failure("network")
                // A server that ignores Range answers 200 with the whole file.
                if (code == 200) offset = 0
                val remaining = http.contentLengthLong
                val total = if (remaining >= 0) offset + remaining else spec.size
                var received = offset
                var lastReport = 0L
                http.inputStream.use { input ->
                    FileOutputStream(part, offset > 0).use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            output.write(buffer, 0, count)
                            received += count
                            val now = System.nanoTime()
                            if (now - lastReport > REPORT_NANOS) {
                                lastReport = now
                                report(spec, received, total)
                            }
                        }
                    }
                }
                if (total > 0 && received != total) throw Failure("network")
                report(spec, received, total)
                return
            } finally {
                http.disconnect()
            }
        }
        throw Failure("network")
    }

    private fun publish(spec: Spec, state: String, vararg extra: Pair<String, Any?>) =
        UpdateDownload.publish(mapOf("state" to state, "version" to spec.version) + extra)

    private fun report(spec: Spec, received: Long, total: Long) {
        publish(spec, "downloading", "received" to received, "total" to total)
        notify(PROGRESS_ID, progressNotification(spec, received, total, false))
    }

    private fun digest(file: File): String {
        val hash = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        return hash.digest().joinToString("") { "%02x".format(it) }
    }

    private fun notificationManager() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun notify(id: Int, notification: Notification) {
        try {
            notificationManager().notify(id, notification)
        } catch (_: SecurityException) {
            // Notifications turned off: the download itself carries on.
        }
    }

    private fun createChannels(texts: Map<String, String>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        notificationManager().apply {
            // Re-creating a channel only renames it, which keeps the language current.
            createNotificationChannel(
                NotificationChannel(CHANNEL_PROGRESS, texts["channelProgress"], NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) },
            )
            createNotificationChannel(
                NotificationChannel(CHANNEL_RESULT, texts["channelResult"], NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
    }

    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        this,
        0,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun progressNotification(spec: Spec, received: Long, total: Long, verifying: Boolean): Notification {
        val known = total > 0
        val fraction = if (known) (received.toDouble() / total).coerceIn(0.0, 1.0) else 0.0
        return NotificationCompat.Builder(this, CHANNEL_PROGRESS)
            .setSmallIcon(R.drawable.ic_stat_update)
            .setContentTitle(spec.texts["downloading"])
            .setContentText(
                when {
                    verifying -> spec.texts["verifying"]
                    known -> NumberFormat.getPercentInstance().format(fraction)
                    else -> null
                },
            )
            .setProgress(100, (fraction * 100).toInt(), verifying || !known)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(openApp())
            .apply {
                if (!verifying) {
                    addAction(
                        0,
                        spec.texts["cancel"],
                        PendingIntent.getService(
                            this@UpdateDownloadService,
                            1,
                            Intent(this@UpdateDownloadService, UpdateDownloadService::class.java).setAction(ACTION_CANCEL),
                            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                        ),
                    )
                }
            }
            .build()
    }

    private fun readyNotification(spec: Spec): Notification {
        // Tapping starts the system installer; without the install permission it
        // opens the app, whose Updates section explains what to allow.
        val tap = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()) {
            val uri: Uri = FileProvider.getUriForFile(this, "$packageName.updates", spec.target)
            PendingIntent.getActivity(
                this,
                2,
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        } else {
            openApp()
        }
        return NotificationCompat.Builder(this, CHANNEL_RESULT)
            .setSmallIcon(R.drawable.ic_stat_update)
            .setContentTitle(spec.texts["readyTitle"])
            .setContentText(spec.texts["readyText"])
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setAutoCancel(true)
            .setContentIntent(tap)
            .build()
    }

    private fun failedNotification(spec: Spec): Notification =
        NotificationCompat.Builder(this, CHANNEL_RESULT)
            .setSmallIcon(R.drawable.ic_stat_update)
            .setContentTitle(spec.texts["failedTitle"])
            .setContentText(spec.texts["failedText"])
            .setCategory(NotificationCompat.CATEGORY_ERROR)
            .setAutoCancel(true)
            .setContentIntent(openApp())
            .build()

    companion object {
        private const val ACTION_START = "dev.inkora.inkora.UPDATE_START"
        private const val ACTION_CANCEL = "dev.inkora.inkora.UPDATE_CANCEL"
        private const val CHANNEL_PROGRESS = "update_download"
        private const val CHANNEL_RESULT = "update_result"
        private const val PROGRESS_ID = 4101
        private const val RESULT_ID = 4102
        private const val REPORT_NANOS = 500_000_000L

        /** Starts (or joins) the download. Called while the app is on screen. */
        fun start(
            context: Context,
            url: String,
            path: String,
            sha256: String,
            version: String,
            size: Long,
            texts: Map<String, String>,
        ) {
            ContextCompat.startForegroundService(
                context,
                Intent(context, UpdateDownloadService::class.java)
                    .setAction(ACTION_START)
                    .putExtra("url", url)
                    .putExtra("path", path)
                    .putExtra("sha256", sha256)
                    .putExtra("version", version)
                    .putExtra("size", size)
                    .putExtra("texts", android.os.Bundle().apply { texts.forEach { (key, value) -> putString(key, value) } }),
            )
        }

        fun cancel(context: Context) {
            context.startService(Intent(context, UpdateDownloadService::class.java).setAction(ACTION_CANCEL))
        }
    }
}
