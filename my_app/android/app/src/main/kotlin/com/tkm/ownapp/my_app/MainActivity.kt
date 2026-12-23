package com.tkm.ownapp.my_app

import android.app.Activity
import android.content.Intent
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "requestEnable") requestEnable(result) else result.notImplemented()
            }
    }

    // Asks Play Services whether location settings are fine and, if not, shows
    // the system "turn on location" dialog. The user must approve it.
    private fun requestEnable(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "A location request is already open.", null)
            return
        }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000L).build()
        val settings = LocationSettingsRequest.Builder().addLocationRequest(request).build()
        LocationServices.getSettingsClient(this)
            .checkLocationSettings(settings)
            .addOnSuccessListener { result.success("alreadyEnabled") }
            .addOnFailureListener { error ->
                if (error is ResolvableApiException) {
                    pending = result
                    try {
                        error.startResolutionForResult(this, REQUEST_CODE)
                    } catch (e: Exception) {
                        pending = null
                        result.success("unsupported")
                    }
                } else {
                    result.success("unsupported")
                }
            }
    }

    @Deprecated("Part of the Activity result API that Flutter plugins still use.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CODE) return
        pending?.success(if (resultCode == Activity.RESULT_OK) "enabled" else "declined")
        pending = null
    }

    override fun onDestroy() {
        pending = null
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "com.tkm.ownapp/location_settings"
        const val REQUEST_CODE = 7842
    }
}
