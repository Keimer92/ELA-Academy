package com.keimerlabs.ela_academy

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.CancellationException

/// Servicio en primer plano que descarga el APK de actualización mostrando el
/// progreso en la barra de notificaciones (icono de la app, barra y botón
/// Cancelar). Al terminar lanza la instalación automáticamente.
class UpdateDownloadService : Service() {
    companion object {
        const val ACTION_START = "com.keimerlabs.ela_academy.START_UPDATE_DOWNLOAD"
        const val ACTION_CANCEL = "com.keimerlabs.ela_academy.CANCEL_UPDATE_DOWNLOAD"
        const val EXTRA_URL = "url"
        const val EXTRA_FILE_NAME = "fileName"
        const val EXTRA_SHA256 = "sha256"
        const val EXTRA_LABEL = "label"

        @Volatile private var cancelRequested = false
        @Volatile private var activeConnection: HttpURLConnection? = null
        @Volatile private var running = false

        fun start(context: Context, url: String, fileName: String, sha256: String, label: String) {
            cancelRequested = false
            val intent = Intent(context, UpdateDownloadService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_URL, url)
                putExtra(EXTRA_FILE_NAME, fileName)
                putExtra(EXTRA_SHA256, sha256)
                putExtra(EXTRA_LABEL, label)
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun cancel(context: Context) {
            cancelRequested = true
            try {
                activeConnection?.disconnect()
            } catch (_: Exception) {
            }
            if (!running) {
                UpdateNotifications.manager(context).cancel(UpdateNotifications.NOTIF_ID)
            } else {
                try {
                    context.startService(
                        Intent(context, UpdateDownloadService::class.java).setAction(ACTION_CANCEL),
                    )
                } catch (_: Exception) {
                }
            }
        }
    }

    private var worker: Thread? = null
    private var versionLabel: String = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        UpdateNotifications.ensureChannel(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            cancelRequested = true
            try {
                activeConnection?.disconnect()
            } catch (_: Exception) {
            }
            return START_NOT_STICKY
        }
        if (intent?.action != ACTION_START || running) {
            if (!running) stopSelf()
            return START_NOT_STICKY
        }
        val url = intent.getStringExtra(EXTRA_URL).orEmpty()
        val fileName = intent.getStringExtra(EXTRA_FILE_NAME).orEmpty()
        val sha256 = intent.getStringExtra(EXTRA_SHA256).orEmpty()
        versionLabel = intent.getStringExtra(EXTRA_LABEL).orEmpty()
        if (url.isEmpty() || fileName.isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }
        cancelRequested = false
        running = true
        startForegroundCompat(buildNotification("Preparando descarga…", null, true))
        worker = Thread({ runDownload(url, fileName, sha256) }, "ela-update-download").also {
            it.start()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        try {
            activeConnection?.disconnect()
        } catch (_: Exception) {
        }
        running = false
        super.onDestroy()
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                UpdateNotifications.NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(UpdateNotifications.NOTIF_ID, notification)
        }
    }

    private fun buildNotification(
        text: String,
        progress: Int?,
        showCancel: Boolean,
    ): Notification {
        val builder = UpdateNotifications
            .baseBuilder(this, "Actualizando ELA Academy", text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(UpdateNotifications.openAppIntent(this))
        if (progress == null) {
            builder.setProgress(0, 0, true)
        } else {
            builder.setProgress(100, progress.coerceIn(0, 100), false)
        }
        if (showCancel) {
            val cancelIntent = PendingIntent.getBroadcast(
                this,
                1,
                Intent(this, UpdateActionReceiver::class.java).setAction(ACTION_CANCEL),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(0, "Cancelar", cancelIntent)
        }
        return builder.build()
    }

    private fun updateNotification(text: String, progress: Int?, showCancel: Boolean = true) {
        UpdateNotifications.manager(this)
            .notify(UpdateNotifications.NOTIF_ID, buildNotification(text, progress, showCancel))
    }

    private fun runDownload(url: String, fileName: String, sha256: String) {
        val dir = File(filesDir, "updates").apply { mkdirs() }
        val target = File(dir, fileName)
        val partial = File(dir, "$fileName.part")
        try {
            if (target.exists() && target.length() > 0 &&
                (sha256.isEmpty() || sha256.equals(sha256Of(target), ignoreCase = true))
            ) {
                finishDownload(target)
                return
            }
            val connection = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 20000
                readTimeout = 30000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "ELA-Academy-Updater")
            }
            activeConnection = connection
            if (cancelRequested) throw CancellationException("cancelada")
            val code = connection.responseCode
            if (code !in 200..299) throw IOException("La descarga falló ($code).")
            val total = connection.contentLengthLong
            if (partial.exists()) partial.delete()
            var received = 0L
            var lastPercent = -1
            var lastUpdate = 0L
            connection.inputStream.use { input ->
                FileOutputStream(partial).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        if (cancelRequested) throw CancellationException("cancelada")
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        received += read
                        if (total > 0) {
                            val percent = ((received * 100) / total).toInt().coerceIn(0, 100)
                            val now = System.currentTimeMillis()
                            if (percent != lastPercent &&
                                (now - lastUpdate >= 200 || percent == 100)
                            ) {
                                lastPercent = percent
                                lastUpdate = now
                                updateNotification(
                                    "Descargando versión $versionLabel… $percent%",
                                    percent,
                                )
                            }
                        }
                    }
                }
            }
            if (cancelRequested) throw CancellationException("cancelada")
            if (total > 0 && received != total) {
                throw IOException("La descarga quedó incompleta.")
            }
            if (sha256.isNotEmpty() &&
                !sha256.equals(sha256Of(partial), ignoreCase = true)
            ) {
                throw IOException("El archivo descargado está dañado (hash no coincide).")
            }
            if (target.exists()) target.delete()
            if (!partial.renameTo(target)) {
                throw IOException("No se pudo guardar el APK descargado.")
            }
            finishDownload(target)
        } catch (_: CancellationException) {
            partial.delete()
            cleanupCancelled()
        } catch (e: Exception) {
            partial.delete()
            if (cancelRequested) {
                cleanupCancelled()
            } else {
                failDownload(e.message ?: "Error desconocido")
            }
        } finally {
            activeConnection = null
        }
    }

    private fun finishDownload(file: File) {
        updateNotification("Instalando actualización…", null, showCancel = false)
        running = false
        ApkInstallHelper.install(this, file)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun cleanupCancelled() {
        running = false
        UpdateNotifications.manager(this).cancel(UpdateNotifications.NOTIF_ID)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun failDownload(message: String) {
        running = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        ApkInstallHelper.notifyError(this, message)
        stopSelf()
    }

    private fun sha256Of(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
