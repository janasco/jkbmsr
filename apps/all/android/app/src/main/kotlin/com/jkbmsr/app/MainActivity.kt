package com.jkbmsr.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.os.UserManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// Must extend FlutterFragmentActivity, not FlutterActivity. local_auth
// (biometric unlock in Remote mode) attaches a BiometricPrompt to the host
// FragmentActivity; against a plain FlutterActivity it cannot obtain an
// androidx Fragment and the prompt fails.
//
// This activity hosts the three native seams the absorbed apps used:
//   * jkbmsr/security: cloned-profile detection (Remote mode clone guard)
//   * jkbmsr_alerts notification channel (Remote mode FCM alerts)
//   * com.jkbmsr.ble/self_update: sideload APK install handoff (Bluetooth mode)
class MainActivity : FlutterFragmentActivity() {
    private val securityChannel = "jkbmsr/security"
    private val selfUpdateChannel = "com.jkbmsr.ble/self_update"

    companion object {
        // Must equal the manifest's default_notification_channel_id.
        private const val ALERT_CHANNEL_ID = "jkbmsr_alerts"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannel()
    }

    private fun createAlertChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(ALERT_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            ALERT_CHANNEL_ID,
            "Battery & gateway alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Critical battery conditions and gateway offline alerts"
        }
        manager.createNotificationChannel(channel)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "isClonedProfile") {
                    result.success(isRunningInClonedProfile())
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, selfUpdateChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> installApk(call.argument<String>("path"), result)
                    "canInstall" -> result.success(hasInstallPermission())
                    else -> result.notImplemented()
                }
            }
    }

    // OEM "Dual Apps" / "Clone Apps" features run this same install inside a
    // second Android user profile. The real primary install is user serial 0.
    private fun isRunningInClonedProfile(): Boolean {
        val userManager = getSystemService(Context.USER_SERVICE) as? UserManager ?: return false
        val serial = userManager.getSerialNumberForUser(Process.myUserHandle())
        return serial != 0L
    }

    private fun hasInstallPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return packageManager.canRequestPackageInstalls()
        }
        return true
    }

    private fun installApk(path: String?, result: MethodChannel.Result) {
        try {
            if (path == null) {
                result.error("not_found", "APK path missing", null)
                return
            }
            val apk = File(path)
            if (!apk.exists()) {
                result.error("not_found", "APK file missing", null)
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
            val intent = Intent(Intent.ACTION_INSTALL_PACKAGE)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !hasInstallPermission()) {
                startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                result.success(false)
                return
            }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("install_failed", e.message, null)
        }
    }
}
