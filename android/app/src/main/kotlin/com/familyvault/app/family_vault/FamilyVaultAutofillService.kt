package com.familyvault.app.family_vault

import android.app.PendingIntent
import android.app.assist.AssistStructure
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveRequest
import android.text.InputType
import android.view.autofill.AutofillId
import android.widget.RemoteViews
import androidx.annotation.RequiresApi

/**
 * Offers "Fill from FamilyVault" on login forms in other apps and browsers.
 * It never holds passwords: choosing the entry opens [AutofillAuthActivity],
 * which unlocks the vault and hands back one login.
 */
@RequiresApi(Build.VERSION_CODES.O)
class FamilyVaultAutofillService : AutofillService() {

    private class Fields {
        var username: AutofillId? = null
        var password: AutofillId? = null
        var lastText: AutofillId? = null
        var webDomain: String? = null
    }

    override fun onFillRequest(request: FillRequest, cancellationSignal: CancellationSignal, callback: FillCallback) {
        val structure = request.fillContexts.last().structure
        val pkg = structure.activityComponent?.packageName
        if (pkg == packageName) {
            callback.onSuccess(null) // never offer to fill ourselves
            return
        }
        val fields = Fields()
        for (i in 0 until structure.windowNodeCount) walk(structure.getWindowNodeAt(i).rootViewNode, fields)
        val passwordId = fields.password
        if (passwordId == null) {
            callback.onSuccess(null)
            return
        }
        val usernameId = fields.username ?: fields.lastText

        val auth = Intent(this, AutofillAuthActivity::class.java).apply {
            putExtra(AutofillAuthActivity.EXTRA_PACKAGE, pkg)
            putExtra(AutofillAuthActivity.EXTRA_DOMAIN, fields.webDomain)
            putExtra(AutofillAuthActivity.EXTRA_PASSWORD_ID, passwordId)
            putExtra(AutofillAuthActivity.EXTRA_USERNAME_ID, usernameId)
        }
        val pending = PendingIntent.getActivity(
            this,
            (System.currentTimeMillis() and 0x7fffffff).toInt(),
            auth,
            PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
        val label = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
            setTextViewText(android.R.id.text1, "Fill from FamilyVault")
        }
        @Suppress("DEPRECATION")
        val dataset = Dataset.Builder(label).apply {
            setValue(passwordId, null)
            if (usernameId != null) setValue(usernameId, null)
            setAuthentication(pending.intentSender)
        }.build()
        callback.onSuccess(FillResponse.Builder().addDataset(dataset).build())
    }

    // FamilyVault does not save logins from other apps; that stays a deliberate, in-app step.
    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        callback.onSuccess()
    }

    private fun walk(node: AssistStructure.ViewNode, f: Fields) {
        if (f.webDomain == null && !node.webDomain.isNullOrEmpty()) f.webDomain = node.webDomain
        val id = node.autofillId
        if (id != null && node.autofillType == android.view.View.AUTOFILL_TYPE_TEXT) {
            val hints = node.autofillHints?.map { it.lowercase() } ?: emptyList()
            val type = node.inputType
            val variation = type and InputType.TYPE_MASK_VARIATION
            val isText = (type and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT
            val looksPassword = hints.any { it.contains("password") } ||
                (isText && (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD))
            val looksUser = hints.any { it.contains("username") || it.contains("email") } ||
                (isText && variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
            when {
                looksPassword -> if (f.password == null) f.password = id
                looksUser -> if (f.username == null) f.username = id
                isText && f.password == null -> f.lastText = id // field just before the password
            }
        }
        for (i in 0 until node.childCount) walk(node.getChildAt(i), f)
    }
}
