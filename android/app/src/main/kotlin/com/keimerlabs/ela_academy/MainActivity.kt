package com.keimerlabs.ela_academy

import android.Manifest
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "ela_academy/files"
    private val updaterChannelName = "ela_academy/updater"
    private val selfieRequestCode = 7412
    private val notifPermissionRequestCode = 7413
    private var pendingSelfieResult: MethodChannel.Result? = null
    private var selfieFile: File? = null
    // APK que espera a que el usuario conceda "instalar apps desconocidas".
    private var pendingInstallFile: File? = null
    // Descarga pendiente de iniciar mientras se concede POST_NOTIFICATIONS.
    private var pendingUpdateDownload: Array<String>? = null

    companion object {
        const val EXTRA_PENDING_APK = "pending_apk"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        UpdateNotifications.manager(this).cancel(UpdateNotifications.RESULT_NOTIF_ID)
        handlePendingApk(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        UpdateNotifications.manager(this).cancel(UpdateNotifications.RESULT_NOTIF_ID)
        handlePendingApk(intent)
        maybeLaunchPendingInstall()
    }

    private fun handlePendingApk(intent: Intent?) {
        val path = intent?.getStringExtra(EXTRA_PENDING_APK) ?: return
        val file = File(path)
        if (!file.exists()) return
        pendingInstallFile = file
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            requestInstallPermission(file)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "captureSelfie" -> {
                        if (pendingSelfieResult != null) {
                            result.error("busy", "Ya hay una captura en curso", null)
                            return@setMethodCallHandler
                        }
                        try {
                            launchSelfieCapture(result)
                        } catch (e: Exception) {
                            pendingSelfieResult = null
                            selfieFile = null
                            result.error("camera_failed", e.message, null)
                        }
                    }
                    "openWithWps" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("bad_args", "path es obligatorio", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(openWithWps(File(path)))
                        } catch (e: Exception) {
                            if (e.message == "wps_not_installed") {
                                result.error("wps_not_installed", "WPS Office no está instalado", null)
                            } else {
                                result.error("open_failed", e.message, null)
                            }
                        }
                    }
                    "openWhatsapp" -> {
                        val number = call.argument<String>("number")
                        val text = call.argument<String>("text") ?: ""
                        if (number.isNullOrEmpty()) {
                            result.error("bad_args", "number es obligatorio", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(openWhatsapp(number, text))
                        } catch (e: Exception) {
                            result.error("open_failed", e.message, null)
                        }
                    }
                    "shareWhatsappImage" -> {
                        val path = call.argument<String>("path")
                        val text = call.argument<String>("text") ?: ""
                        val number = call.argument<String>("number") ?: ""
                        if (path.isNullOrEmpty()) {
                            result.error("bad_args", "path es obligatorio", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(shareWhatsappImage(File(path), text, number))
                        } catch (e: Exception) {
                            result.error("share_failed", e.message, null)
                        }
                    }
                    "saveToDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (fileName == null || bytes == null) {
                            result.error("bad_args", "fileName y bytes son obligatorios", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveToDownloads(fileName, bytes))
                        } catch (e: Exception) {
                            result.error("save_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("bad_args", "path es obligatorio", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(installApk(File(path)))
                        } catch (e: Exception) {
                            result.error("install_failed", e.message, null)
                        }
                    }
                    "startBackgroundDownload" -> {
                        val url = call.argument<String>("url")
                        val fileName = call.argument<String>("fileName")
                        val sha256 = call.argument<String>("sha256") ?: ""
                        val label = call.argument<String>("versionLabel") ?: ""
                        if (url.isNullOrEmpty() || fileName.isNullOrEmpty()) {
                            result.error("bad_args", "url y fileName son obligatorios", null)
                            return@setMethodCallHandler
                        }
                        try {
                            startBackgroundDownload(url, fileName, sha256, label)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("download_failed", e.message, null)
                        }
                    }
                    "cancelBackgroundDownload" -> {
                        UpdateDownloadService.cancel(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // La descarga puede terminar sin permiso de instalación: se abre
        // Ajustes desde la actividad y al volver se lanza el instalador.
        UpdateInstallState.permissionHandler = { file ->
            runOnUiThread {
                try {
                    requestInstallPermission(file)
                } catch (_: Exception) {
                    UpdateInstallState.permissionHandler = null
                    ApkInstallHelper.requestPermission(this, file)
                }
            }
        }
    }

    private fun startBackgroundDownload(
        url: String,
        fileName: String,
        sha256: String,
        label: String,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pendingUpdateDownload = arrayOf(url, fileName, sha256, label)
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                notifPermissionRequestCode,
            )
            return
        }
        UpdateDownloadService.start(this, url, fileName, sha256, label)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == notifPermissionRequestCode) {
            val pending = pendingUpdateDownload
            pendingUpdateDownload = null
            if (pending != null) {
                UpdateDownloadService.start(this, pending[0], pending[1], pending[2], pending[3])
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun launchSelfieCapture(result: MethodChannel.Result) {
        val dir = File(cacheDir, "avatars").apply { mkdirs() }
        val file = File(dir, "selfie_${System.currentTimeMillis()}.jpg")
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
            putExtra(MediaStore.EXTRA_OUTPUT, uri)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (intent.resolveActivity(packageManager) == null) {
            result.error("no_camera", "No hay una app de cámara disponible", null)
            return
        }
        pendingSelfieResult = result
        selfieFile = file
        startActivityForResult(intent, selfieRequestCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == selfieRequestCode) {
            val result = pendingSelfieResult
            pendingSelfieResult = null
            val file = selfieFile
            selfieFile = null
            if (result == null) return
            if (resultCode == RESULT_OK && file != null && file.exists() && file.length() > 0) {
                result.success(file.absolutePath)
            } else {
                try {
                    file?.delete()
                } catch (_: Exception) {
                }
                result.success(null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onResume() {
        super.onResume()
        UpdateInstallState.activityResumed = true
        UpdateNotifications.manager(this).cancel(UpdateNotifications.RESULT_NOTIF_ID)
        maybeLaunchPendingInstall()
    }

    override fun onPause() {
        UpdateInstallState.activityResumed = false
        super.onPause()
    }

    private fun maybeLaunchPendingInstall() {
        val pending = pendingInstallFile ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.canRequestPackageInstalls()
        ) {
            pendingInstallFile = null
            try {
                launchApkInstaller(pending)
            } catch (_: Exception) {
                // Si el archivo ya no está o el instalador falla, el usuario
                // puede reintentar desde el diálogo de actualización (el APK
                // descargado se reutiliza sin volver a bajarlo).
            }
        }
    }

    override fun onDestroy() {
        UpdateInstallState.permissionHandler = null
        super.onDestroy()
    }

    /// Abre los Ajustes para permitir "instalar apps desconocidas".
    private fun requestInstallPermission(file: File) {
        pendingInstallFile = file
        val settings = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:$packageName"),
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(settings)
    }

    /// Abre el instalador del sistema con el APK descargado. Devuelve false si
    /// faltaba el permiso y se abrieron los Ajustes; al volver con el permiso
    /// concedido, onResume relanza la instalación automáticamente.
    private fun installApk(file: File): Boolean {
        if (!file.exists()) {
            throw IllegalStateException("No existe el APK: ${file.absolutePath}")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            // Android exige autorizar "instalar apps desconocidas" por app.
            requestInstallPermission(file)
            return false
        }
        pendingInstallFile = null
        launchApkInstaller(file)
        return true
    }

    private fun launchApkInstaller(file: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            clipData = ClipData.newRawUri("apk", uri)
        }
        startActivity(intent)
    }

    private val wpsPackages = listOf(
        "cn.wps.moffice_eng",
        "cn.wps.moffice_i18n",
        "cn.wps.moffice_eng.xiaomi.lite",
    )

    /// Abre un documento en WPS Office (necesario para exportar certificados en Android).
    private fun openWithWps(file: File): Boolean {
        if (!file.exists()) {
            throw IllegalStateException("No existe el archivo: ${file.absolutePath}")
        }
        val wps = wpsPackages.firstOrNull { pkg ->
            try {
                packageManager.getPackageInfo(pkg, 0)
                true
            } catch (_: Exception) {
                false
            }
        } ?: throw IllegalStateException("wps_not_installed")

        val dir = File(cacheDir, "certificates").apply { mkdirs() }
        val target = File(dir, file.name)
        if (file.absolutePath != target.absolutePath) {
            file.copyTo(target, overwrite = true)
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", target)
        val mime = when (file.extension.lowercase()) {
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "pdf" -> "application/pdf"
            else -> "application/octet-stream"
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            setPackage(wps)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return true
    }

    /// Comparte la imagen del recibo con WhatsApp (imagen + caption).
    private fun shareWhatsappImage(file: File, text: String, number: String): Boolean {
        if (!file.exists()) return false
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val packages = listOf("com.whatsapp", "com.whatsapp.w4b")
        val pkg = packages.firstOrNull { p ->
            try {
                packageManager.getPackageInfo(p, 0)
                true
            } catch (_: Exception) {
                false
            }
        } ?: return false
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TEXT, text)
            val clean = number.replace(Regex("[^0-9]"), "")
            if (clean.isNotEmpty()) putExtra("jid", "$clean@s.whatsapp.net")
            clipData = ClipData.newUri(contentResolver, "recibo", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            setPackage(pkg)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    /// Abre WhatsApp con el chat del número y el mensaje prellenado.
    private fun openWhatsapp(number: String, text: String): Boolean {
        val clean = number.replace(Regex("[^0-9]"), "")
        val url = "https://wa.me/$clean?text=" + Uri.encode(text)
        val packages = listOf("com.whatsapp", "com.whatsapp.w4b")
        val pkg = packages.firstOrNull { p ->
            try {
                packageManager.getPackageInfo(p, 0)
                true
            } catch (_: Exception) {
                false
            }
        }
        if (pkg != null) {
            val direct = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                setPackage(pkg)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                startActivity(direct)
                return true
            } catch (_: Exception) {
            }
        }
        return try {
            val fallback = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(fallback)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun saveToDownloads(fileName: String, bytes: ByteArray): String {
        val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/ELA Academy"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("No se pudo crear el archivo en Downloads")
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Downloads/ELA Academy/$fileName"
        }
        val dir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "ELA Academy",
        )
        if (!dir.exists()) dir.mkdirs()
        val file = File(dir, fileName)
        file.writeBytes(bytes)
        return file.absolutePath
    }
}
