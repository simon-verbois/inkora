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
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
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
import java.util.UUID

/** Main-thread state shared by the foreground service and the Flutter channels. */
object UpdateDownload {
    var last: Map<String, Any?> = mapOf("state" to "idle")
        private set
    private var lastFinished: Map<String, Any?>? = null
    private val listeners = mutableSetOf<(Map<String, Any?>) -> Unit>()

    fun stateFor(transferId: String): Map<String, Any?>? = when (transferId) {
        last["transferId"] -> last
        lastFinished?.get("transferId") -> lastFinished
        else -> null
    }

    fun listen(listener: (Map<String, Any?>) -> Unit): () -> Unit {
        listeners.add(listener)
        return { listeners.remove(listener) }
    }

    fun publish(state: Map<String, Any?>, finished: Boolean = false) {
        last = state
        if (finished) lastFinished = state
        listeners.toList().forEach { it(state) }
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
    ) {
        val id: String = UUID.randomUUID().toString()

        @Volatile
        private var stopped: String? = null
        private var connection: HttpURLConnection? = null
        private var committed = false

        fun checkRunning() {
            stopped?.let { throw Failure(it) }
        }

        @Synchronized
        fun attach(http: HttpURLConnection) {
            checkRunning()
            connection = http
        }

        @Synchronized
        fun detach() {
            connection = null
        }

        fun stop(reason: String) {
            val http = synchronized(this) {
                if (committed || stopped != null) return
                stopped = reason
                connection
            }
            http?.disconnect()
        }

        @Synchronized
        fun commit(part: File) {
            checkRunning()
            if (!part.renameTo(target)) throw Failure("network")
            committed = true
        }

        fun state(name: String, vararg extra: Pair<String, Any?>) =
            mapOf("transferId" to id, "version" to version, "state" to name) + extra
    }

    private class Failure(val reason: String) : IOException(reason)

    private val main = Handler(Looper.getMainLooper())
    private var running: Spec? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val transferId = intent?.getStringExtra(TRANSFER_ID)
        val spec = active?.takeIf { it.id == transferId }
        when (intent?.action) {
            ACTION_START -> if (spec != null) {
                if (running == null) {
                    running = spec
                    try {
                        createChannels(spec.texts)
                        startInForeground(progressNotification(spec, 0, spec.size, false))
                        Thread({ run(spec) }, "inkora-update-download").start()
                    } catch (_: Exception) {
                        finish(spec.state("failed", "error" to "network"))
                    }
                }
            } else if (active == null) {
                // A service start may be delivered after its process lost the request.
                createChannels(emptyMap())
                startInForeground(NotificationCompat.Builder(this, CHANNEL_PROGRESS).setSmallIcon(R.drawable.ic_stat_update).build())
                stopSelf(startId)
            }
            ACTION_CANCEL -> {
                spec?.stop("cancelled")
                if (active == null) stopSelf(startId)
            }
            else -> if (active == null) stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    /** Android 15 caps data-sync services. Leave the partial file for a retry. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        running?.stop("network")
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
    }

    override fun onDestroy() {
        running?.stop("network")
        super.onDestroy()
    }

    private fun startInForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(PROGRESS_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(PROGRESS_ID, notification)
        }
    }

    private fun run(spec: Spec) {
        val part = File(spec.target.path + ".part")
        val state = try {
            notificationManager().cancel(RESULT_ID)
            spec.checkRunning()
            // Only the active service can remove partial files for older releases.
            spec.target.parentFile?.listFiles()?.forEach { file ->
                if (file != spec.target && file != part && file.isFile) file.delete()
            }
            transfer(spec, part)
            spec.checkRunning()
            publish(spec, "verifying", "received" to part.length(), "total" to part.length())
            notify(PROGRESS_ID, progressNotification(spec, part.length(), part.length(), true))
            val digest = digest(spec, part)
            spec.checkRunning()
            if (digest != spec.sha256) {
                part.delete()
                throw Failure("verify")
            }
            spec.commit(part)
            spec.state("done", "path" to spec.target.path)
        } catch (error: Exception) {
            val reason = try {
                spec.checkRunning()
                (error as? Failure)?.reason ?: "network"
            } catch (stopped: Failure) {
                stopped.reason
            }
            if (reason == "cancelled") {
                part.delete()
                spec.state("cancelled")
            } else {
                spec.state("failed", "error" to reason)
            }
        }
        main.post {
            finish(state)
            try {
                when (state["state"]) {
                    "done" -> notify(RESULT_ID, readyNotification(spec))
                    "failed" -> notify(RESULT_ID, failedNotification(spec))
                }
            } catch (error: RuntimeException) {
                Log.w("InkoraUpdate", "Could not post the update result", error)
            }
        }
    }

    private fun finish(state: Map<String, Any?>) {
        running = null
        active = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        UpdateDownload.publish(state, finished = true)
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
            try {
                spec.attach(http)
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
                            spec.checkRunning()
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
                spec.detach()
                http.disconnect()
            }
        }
        throw Failure("network")
    }

    private fun publish(spec: Spec, state: String, vararg extra: Pair<String, Any?>) {
        main.post {
            if (active === spec) UpdateDownload.publish(spec.state(state, *extra))
        }
    }

    private fun report(spec: Spec, received: Long, total: Long) {
        publish(spec, "downloading", "received" to received, "total" to total)
        notify(PROGRESS_ID, progressNotification(spec, received, total, false))
    }

    private fun digest(spec: Spec, file: File): String {
        val hash = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                spec.checkRunning()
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
                NotificationChannel(CHANNEL_PROGRESS, texts["channelProgress"] ?: applicationInfo.loadLabel(packageManager), NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) },
            )
            createNotificationChannel(
                NotificationChannel(CHANNEL_RESULT, texts["channelResult"] ?: applicationInfo.loadLabel(packageManager), NotificationManager.IMPORTANCE_DEFAULT),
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
                            Intent(this@UpdateDownloadService, UpdateDownloadService::class.java)
                                .setAction(ACTION_CANCEL)
                                .setData(Uri.fromParts("inkora-update", spec.id, null))
                                .putExtra(TRANSFER_ID, spec.id),
                            PendingIntent.FLAG_IMMUTABLE,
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
        private const val TRANSFER_ID = "transferId"
        private const val CHANNEL_PROGRESS = "update_download"
        private const val CHANNEL_RESULT = "update_result"
        private const val PROGRESS_ID = 4101
        private const val RESULT_ID = 4102
        private const val REPORT_NANOS = 500_000_000L

        // Accessed on the main thread by the activity and the service lifecycle.
        private var active: Spec? = null

        /** Reserve the request before starting the service and return its identity. */
        fun start(
            context: Context,
            url: String,
            path: String,
            sha256: String,
            version: String,
            size: Long,
            texts: Map<String, String>,
        ): String {
            require(url.startsWith("https://github.com/")) { "Not a GitHub release URL." }
            val folder = File(context.cacheDir, "updates").canonicalFile
            val target = File(path).canonicalFile
            require(target.parentFile == folder && target.name.endsWith(".apk")) { "Not an update file." }
            val expected = sha256.lowercase()
            active?.let { running ->
                check(running.version == version && running.target == target && running.sha256 == expected) {
                    "A different update download is active."
                }
                return running.id
            }
            val spec = Spec(url, target, expected, version, size, texts)
            ContextCompat.startForegroundService(
                context,
                Intent(context, UpdateDownloadService::class.java)
                    .setAction(ACTION_START)
                    .putExtra(TRANSFER_ID, spec.id),
            )
            active = spec
            UpdateDownload.publish(spec.state("downloading", "received" to 0L, "total" to size))
            return spec.id
        }

        fun cancel(transferId: String) {
            active?.takeIf { it.id == transferId }?.stop("cancelled")
        }
    }
}
