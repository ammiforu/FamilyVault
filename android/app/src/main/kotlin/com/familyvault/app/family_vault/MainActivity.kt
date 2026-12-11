package com.familyvault.app.family_vault

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.autofill.AutofillManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity is required by local_auth for the fingerprint prompt.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "familyvault/system").setMethodCallHandler { call, result ->
            when (call.method) {
                // "supported" | "on" | "off"
                "autofillStatus" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        result.success("unsupported")
                    } else {
                        val m = getSystemService(AutofillManager::class.java)
                        result.success(
                            when {
                                m == null || !m.isAutofillSupported -> "unsupported"
                                m.hasEnabledAutofillServices() -> "on"
                                else -> "off"
                            },
                        )
                    }
                }
                "openAutofillSettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
