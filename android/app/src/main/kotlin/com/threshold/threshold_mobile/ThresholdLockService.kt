package com.threshold.threshold_mobile

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Build
import android.view.accessibility.AccessibilityEvent

/**
 * The power behind "For nothing", and the backstop behind the threshold.
 *
 * Locking used to run through device admin, and that is why the phone kept
 * asking for the PIN afterwards: an admin-initiated lock raises Android's
 * "strong auth required" flag, which deliberately refuses biometrics until
 * the primary credential has been entered once. GLOBAL_ACTION_LOCK_SCREEN
 * is the same lock the power button performs - user-initiated, no flag, so
 * the fingerprint still opens the phone on the way back in.
 *
 * The second job: when the ritual is standing and the user swipes home,
 * this service sees the launcher come forward and puts the ritual back.
 * The activity's own onUserLeaveHint covers the same ground; this catches
 * the departures that never reach it.
 */
class ThresholdLockService : AccessibilityService() {

    companion object {
        /**
         * Live, not remembered. A stored "granted" boolean goes stale the
         * moment the user revokes the service in Settings; a reference that
         * only exists while the system holds us bound cannot lie.
         */
        @Volatile
        var instance: ThresholdLockService? = null
            private set
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!ThresholdSentry.standing) return
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return
        }
        val pkg = event.packageName?.toString() ?: return
        if (pkg == packageName) return
        val errand = ThresholdSentry.errandPackage
        if (errand != null) {
            // On an errand: that app, and the few system surfaces it passes
            // through. Anything else - home, recents, a link opening the
            // browser - is the phone being reached for, and the ritual
            // comes back.
            if (Errands.allowedDuring(this, errand, pkg)) return
            ThresholdSentry.returnNow(this)
            return
        }
        // Only the launcher. An unfiltered backstop would shove the ritual
        // over an incoming call, an alarm, or the assistant - and the home
        // screen is the only place the reported bypass actually lands.
        if (pkg != ThresholdSentry.launcherPackage(this)) return
        ThresholdSentry.returnNow(this)
    }

    override fun onInterrupt() = Unit

    override fun onUnbind(intent: Intent?): Boolean {
        instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    /** Put the screen to sleep the way the power button does. */
    fun lock(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return runCatching {
            performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }.getOrDefault(false)
    }
}
