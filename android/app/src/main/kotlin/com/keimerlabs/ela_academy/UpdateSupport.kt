package com.keimerlabs.ela_academy

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import java.io.File

/// Utilidades compartidas por el actualizador de Android: notificaciones con
/// el icono de la app y el flujo de instalación del APK.
object UpdateNotifications {
    const val CHANNEL_ID = "ela_academy_updates"
    const val NOTIF_ID = 7301
    const val RESULT_NOTIF_ID = 7302

    fun manager(context: Context): NotificationManager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = manager(context)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Actualizaciones",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Descarga e instalación de actualizaciones de ELA Academy"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    /// Icono real de la app (incluye fondo adaptativo) como bitmap para la
    /// notificación.
    fun appIconBitmap(context: Context, size: Int = 192): Bitmap? {
        return try {
            val drawable = context.applicationInfo.loadIcon(context.packageManager)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            bitmap
        } catch (_: Exception) {
            null
        }
    }

    fun openAppIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun baseBuilder(context: Context, title: String, text: String): NotificationCompat.Builder {
        ensureChannel(context)
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
        appIconBitmap(context)?.let { builder.setLargeIcon(it) }
        return builder
    }

    fun cancelAll(context: Context) {
        val manager = manager(context)
        manager.cancel(NOTIF_ID)
        manager.cancel(RESULT_NOTIF_ID)
    }
}

/// Estado compartido en el proceso entre el servicio, los receptores y la
/// actividad.
object UpdateInstallState {
    /// Abre los Ajustes de "instalar apps desconocidas" desde la actividad si
    /// sigue viva; si no, se usa una notificación.
    @Volatile var permissionHandler: ((File) -> Unit)? = null

    /// Evita relanzar la app dos veces tras instalar la actualización.
    @Volatile var relaunched: Boolean = false

    /// Si la actividad está en primer plano puede abrir Ajustes directamente;
    /// si no, se usa una notificación (Android bloquea abrir pantallas desde
    /// segundo plano).
    @Volatile var activityResumed: Boolean = false
}

object ApkInstallHelper {
    private const val PREFS = "ela_updater"
    private const val KEY_PENDING = "pending_apk"
    private const val KEY_CLASSIC_TRIED = "classic_tried"

    fun canInstall(context: Context): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()
    }

    /// Instala el APK: intenta la instalación silenciosa con PackageInstaller
    /// (posible si el sistema lo permite, p. ej. device owner o OEM que lo
    /// autoriza). Si el sistema exige confirmación, el receptor abre la
    /// pantalla de confirmación automáticamente; si el intento falla, usa el
    /// instalador clásico.
    fun install(context: Context, file: File) {
        if (!file.exists()) {
            notifyError(context, "No se encontró el archivo de actualización.")
            return
        }
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_CLASSIC_TRIED, false).apply()
        if (!canInstall(context)) {
            requestPermission(context, file)
            return
        }
        val started = trySilentInstall(context, file)
        if (!started) {
            launchClassic(context, file)
        }
    }

    fun requestPermission(context: Context, file: File) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_PENDING, file.absolutePath).apply()
        val handler = UpdateInstallState.permissionHandler
        if (handler != null && UpdateInstallState.activityResumed) {
            handler(file)
            return
        }
        UpdateNotifications.manager(context).cancel(UpdateNotifications.NOTIF_ID)
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
            putExtra(MainActivity.EXTRA_PENDING_APK, file.absolutePath)
        }
        val pi = PendingIntent.getActivity(
            context,
            3,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notif = UpdateNotifications
            .baseBuilder(
                context,
                "Permiso requerido para actualizar",
                "Toca para habilitar «Instalar apps desconocidas» y continuar con la actualización.",
            )
            .setOngoing(false)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        UpdateNotifications.manager(context).notify(UpdateNotifications.RESULT_NOTIF_ID, notif)
    }

    private fun trySilentInstall(context: Context, file: File): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return false
        return try {
            val installer = context.packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(
                PackageInstaller.SessionParams.MODE_FULL_INSTALL,
            ).apply {
                setSize(file.length())
                // En dispositivos con permiso privilegiado / device owner el
                // sistema instala sin UI; en el resto devuelve
                // STATUS_PENDING_USER_ACTION y se muestra la confirmación.
                try {
                    setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
                } catch (_: Throwable) {
                }
            }
            val sessionId = installer.createSession(params)
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_PENDING, file.absolutePath).apply()
            installer.openSession(sessionId).use { session ->
                session.openWrite("base.apk", 0, file.length()).use { out ->
                    file.inputStream().use { input -> input.copyTo(out) }
                    session.fsync(out)
                }
                val resultIntent = Intent(context, InstallResultReceiver::class.java).apply {
                    action = InstallResultReceiver.ACTION_INSTALL_RESULT
                    putExtra(InstallResultReceiver.EXTRA_SESSION_ID, sessionId)
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_MUTABLE
                    } else {
                        0
                    })
                val pi = PendingIntent.getBroadcast(context, sessionId, resultIntent, flags)
                session.commit(pi.intentSender)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun launchClassic(context: Context, file: File) {
        try {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                clipData = android.content.ClipData.newRawUri("apk", uri)
            }
            context.startActivity(intent)
        } catch (e: Exception) {
            notifyError(context, "No se pudo abrir el instalador: ${e.message}")
        }
    }

    /// Reinicia la app después de instalar. Deja además una notificación de
    /// respaldo (se cancela en cuanto la actividad abre) por si Android
    /// bloquea el inicio de actividades desde segundo plano.
    fun relaunch(context: Context) {
        if (UpdateInstallState.relaunched) return
        UpdateInstallState.relaunched = true
        UpdateNotifications.cancelAll(context)
        UpdateNotifications.ensureChannel(context)
        val notif = UpdateNotifications
            .baseBuilder(context, "Actualización instalada", "Toca para abrir ELA Academy.")
            .setOngoing(false)
            .setAutoCancel(true)
            .setContentIntent(UpdateNotifications.openAppIntent(context))
            .build()
        UpdateNotifications.manager(context).notify(UpdateNotifications.RESULT_NOTIF_ID, notif)
        try {
            val intent = Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            context.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    fun notifyError(context: Context, message: String) {
        UpdateNotifications.manager(context).cancel(UpdateNotifications.NOTIF_ID)
        val notif = UpdateNotifications
            .baseBuilder(context, "No se pudo actualizar", message)
            .setOngoing(false)
            .setAutoCancel(true)
            .setContentIntent(UpdateNotifications.openAppIntent(context))
            .build()
        UpdateNotifications.manager(context).notify(UpdateNotifications.RESULT_NOTIF_ID, notif)
    }
}
