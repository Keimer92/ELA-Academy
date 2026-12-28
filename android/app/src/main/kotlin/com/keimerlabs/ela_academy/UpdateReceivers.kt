package com.keimerlabs.ela_academy

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import java.io.File

/// Acción "Cancelar" de la notificación de descarga.
class UpdateActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == UpdateDownloadService.ACTION_CANCEL) {
            UpdateDownloadService.cancel(context)
        }
    }
}

/// Resultado de la sesión de PackageInstaller (instalación silenciosa o
/// confirmación del sistema).
class InstallResultReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_INSTALL_RESULT = "com.keimerlabs.ela_academy.INSTALL_RESULT"
        const val EXTRA_SESSION_ID = "session_id"
    }

    override fun onReceive(context: Context, intent: Intent) {
        UpdateNotifications.manager(context).cancel(UpdateNotifications.NOTIF_ID)
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm != null) {
                    confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    try {
                        context.startActivity(confirm)
                    } catch (_: Exception) {
                    }
                }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                ApkInstallHelper.relaunch(context)
            }
            else -> {
                // Si el intento con PackageInstaller falla, se prueba una vez
                // con el instalador clásico.
                val prefs = context.getSharedPreferences("ela_updater", Context.MODE_PRIVATE)
                val path = prefs.getString("pending_apk", null)
                val tried = prefs.getBoolean("classic_tried", false)
                if (!path.isNullOrEmpty() && !tried && File(path).exists()) {
                    prefs.edit().putBoolean("classic_tried", true).apply()
                    ApkInstallHelper.launchClassic(context, File(path))
                } else {
                    ApkInstallHelper.notifyError(
                        context,
                        message ?: "No se pudo instalar la actualización.",
                    )
                }
            }
        }
    }
}

/// Al reemplazarse el APK, la app se reinicia automáticamente.
class PackageReplacedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            ApkInstallHelper.relaunch(context)
        }
    }
}
