package com.gokadzev.musify

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The app's activity: audio_service's activity plus a small channel that hands
 * a downloaded update APK to Android's package installer.
 */
class MusifyActivity : AudioServiceActivity() {
  private var pendingApk: File? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "musify/installer")
      .setMethodCallHandler { call, result ->
        if (call.method != "installApk") {
          result.notImplemented()
          return@setMethodCallHandler
        }
        val path = call.argument<String>("path")
        if (path == null) {
          result.error("no_path", "No APK path given", null)
          return@setMethodCallHandler
        }
        try {
          result.success(installApk(File(path)))
        } catch (e: Exception) {
          result.error("install_failed", e.message, null)
        }
      }
  }

  private fun installApk(apk: File): Boolean {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
      !packageManager.canRequestPackageInstalls()
    ) {
      // First time: Android asks the user to allow installs from Musify.
      // The install continues in onResume once they have allowed it.
      pendingApk = apk
      startActivity(
        Intent(
          Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
          Uri.parse("package:$packageName"),
        ),
      )
      return false
    }
    val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
    startActivity(
      Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, "application/vnd.android.package-archive")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      },
    )
    return true
  }

  override fun onResume() {
    super.onResume()
    val apk = pendingApk ?: return
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
      packageManager.canRequestPackageInstalls()
    ) {
      pendingApk = null
      if (apk.exists()) installApk(apk)
    }
  }
}
