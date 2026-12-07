package com.threshold.threshold_mobile

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.provider.Settings
import android.telecom.TelecomManager
import java.io.ByteArrayOutputStream

/**
 * The ritual's two shortcut exits, as apps the user chose.
 *
 * An errand is one app and only that app: while it runs, the sentry stands
 * in errand mode and the accessibility service answers any other app coming
 * forward by putting the threshold back. [allowedDuring] is the short list of
 * system surfaces an errand legitimately passes through.
 */
object Errands {

    /** The Dart side's name for "whatever the phone dials with". */
    private const val DIALER = "dialer"

    private const val ICON_PX = 96

    /** Pickers, permission prompts and the call screen an errand can open. */
    private val SYSTEM_SURFACES = setOf(
        "android",
        "com.android.systemui",
        "com.android.permissioncontroller",
        "com.google.android.permissioncontroller",
        "com.android.providers.media.module",
        "com.google.android.providers.media.module",
        "com.android.documentsui",
        "com.google.android.documentsui",
        "com.android.server.telecom",
        "com.android.incallui",
        "com.samsung.android.incallui",
    )

    fun resolve(context: Context, pkg: String?): String? = when {
        pkg.isNullOrEmpty() -> null
        pkg == DIALER -> defaultDialer(context)
        else -> pkg
    }

    fun launchIntent(context: Context, pkg: String): Intent? {
        val intent = if (pkg == defaultDialer(context)) {
            Intent(Intent.ACTION_DIAL)
        } else {
            context.packageManager.getLaunchIntentForPackage(pkg) ?: return null
        }
        // Not a user leaving: the ritual handed them on. Without this flag
        // onUserLeaveHint fires and the sentry would answer its own errand.
        return intent.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION
        )
    }

    /** Label and icon for one corner, or null when it is not installed. */
    fun info(context: Context, pkg: String?): Map<String, Any>? {
        val real = resolve(context, pkg) ?: return null
        val pm = context.packageManager
        val app = runCatching { pm.getApplicationInfo(real, 0) }.getOrNull()
            ?: return null
        return mapOf(
            "package" to (pkg ?: real),
            "label" to pm.getApplicationLabel(app).toString(),
            "icon" to iconPng(context, real),
        )
    }

    /** Every app with a launcher icon, labels only; icons load per row. */
    fun list(context: Context): List<Map<String, String>> {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.packageName to it.loadLabel(pm).toString() }
            .filter { it.first != context.packageName }
            .distinctBy { it.first }
            .sortedBy { it.second.lowercase() }
            .map { mapOf("package" to it.first, "label" to it.second) }
    }

    /** May [pkg] come forward while [errand] is the errand? */
    fun allowedDuring(context: Context, errand: String, pkg: String): Boolean =
        pkg == errand ||
            pkg == context.packageName ||
            pkg in SYSTEM_SURFACES ||
            pkg == keyboard(context) ||
            // An incoming call is never the user wandering off.
            pkg == defaultDialer(context)

    private fun defaultDialer(context: Context): String? =
        context.getSystemService(TelecomManager::class.java)
            ?.defaultDialerPackage

    private fun keyboard(context: Context): String? =
        Settings.Secure.getString(
            context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD
        )?.substringBefore('/')

    private fun iconPng(context: Context, pkg: String): ByteArray {
        val drawable = context.packageManager.getApplicationIcon(pkg)
        val bitmap = Bitmap.createBitmap(ICON_PX, ICON_PX, Bitmap.Config.ARGB_8888)
        drawable.setBounds(0, 0, ICON_PX, ICON_PX)
        drawable.draw(Canvas(bitmap))
        return ByteArrayOutputStream().use {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
            it.toByteArray()
        }
    }
}
