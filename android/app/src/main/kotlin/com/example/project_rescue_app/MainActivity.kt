package com.example.project_rescue_app

import android.Manifest
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "project_rescue/microphone"
    private val microphonePermissionCode = 2401
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        ).setMethodCallHandler { call, result ->
            if (call.method != "requestMicrophonePermission") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            when {
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO
                ) == PackageManager.PERMISSION_GRANTED -> {
                    result.success("granted")
                }
                pendingResult != null -> {
                    result.error(
                        "permission_request_pending",
                        "A microphone permission request is already in progress.",
                        null
                    )
                }
                else -> {
                    pendingResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.RECORD_AUDIO),
                        microphonePermissionCode
                    )
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != microphonePermissionCode) return

        val result = pendingResult
        pendingResult = null
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            result?.success("granted")
        } else if (!shouldShowRequestPermissionRationale(
                Manifest.permission.RECORD_AUDIO
            )
        ) {
            result?.success("permanentlyDenied")
        } else {
            result?.success("denied")
        }
    }
}
