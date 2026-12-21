package com.halaqaty.mobile

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var pendingMicrophoneResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/microphone_permission",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> requestMicrophone(result)
                "openSettings" -> openAppSettings(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "halaqaty/time_zone",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(TimeZone.getDefault().id)
                else -> result.notImplemented()
            }
        }
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        if (isMicrophoneGranted()) {
            result.success("granted")
            return
        }
        if (pendingMicrophoneResult != null) {
            result.error("request_in_progress", null, null)
            return
        }
        pendingMicrophoneResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            MICROPHONE_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MICROPHONE_REQUEST_CODE) return
        val access = when {
            isMicrophoneGranted() -> "granted"
            // An empty result means the prompt was interrupted, not answered.
            grantResults.isEmpty() -> "denied"
            // After an answered request, "no rationale" means Android will not
            // show the prompt again.
            ActivityCompat.shouldShowRequestPermissionRationale(
                this,
                Manifest.permission.RECORD_AUDIO,
            ) -> "denied"
            else -> "permanentlyDenied"
        }
        pendingMicrophoneResult?.success(access)
        pendingMicrophoneResult = null
    }

    private fun isMicrophoneGranted() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null),
                ),
            )
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("settings_unavailable", error.message, null)
        }
    }

    private companion object {
        const val MICROPHONE_REQUEST_CODE = 7001
    }
}
