package com.familyvault.app.family_vault

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.service.autofill.Dataset
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Runs the Dart `autofillMain` entry point: unlock, pick a login, return it
 * to the app that asked. Cancelling returns nothing.
 */
class AutofillAuthActivity : FlutterFragmentActivity() {

    companion object {
        const val EXTRA_PACKAGE = "fv_package"
        const val EXTRA_DOMAIN = "fv_domain"
        const val EXTRA_PASSWORD_ID = "fv_password_id"
        const val EXTRA_USERNAME_ID = "fv_username_id"
    }

    override fun getDartEntrypointFunctionName(): String = "autofillMain"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "familyvault/autofill").setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> result.success(mapOf("package" to intent.getStringExtra(EXTRA_PACKAGE), "webDomain" to intent.getStringExtra(EXTRA_DOMAIN)))
                "deliver" -> {
                    deliver(call.argument<String>("username") ?: "", call.argument<String>("password") ?: "")
                    result.success(null)
                }
                "cancel" -> {
                    setResult(Activity.RESULT_CANCELED)
                    finish()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun deliver(username: String, password: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            finish()
            return
        }
        @Suppress("DEPRECATION")
        val passwordId = intent.getParcelableExtra<AutofillId>(EXTRA_PASSWORD_ID)
        @Suppress("DEPRECATION")
        val usernameId = intent.getParcelableExtra<AutofillId>(EXTRA_USERNAME_ID)
        if (passwordId == null) {
            setResult(Activity.RESULT_CANCELED)
            finish()
            return
        }
        val label = RemoteViews(packageName, android.R.layout.simple_list_item_1)
        @Suppress("DEPRECATION")
        val dataset = Dataset.Builder(label).apply {
            setValue(passwordId, AutofillValue.forText(password))
            if (usernameId != null && username.isNotEmpty()) setValue(usernameId, AutofillValue.forText(username))
        }.build()
        setResult(Activity.RESULT_OK, Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset))
        finish()
    }
}
