package com.threshold.threshold_mobile

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock

/**
 * The one fact the activity and the accessibility service have to agree on:
 * is a threshold standing right now, and if the user walked away from it,
 * how does it get put back?
 *
 * State lives in the process and nowhere else. A SharedPreference would
 * outlive a crash and leave the phone fighting to reopen a ritual whose
 * screen no longer exists; process memory dies exactly when the ritual
 * does, which is the correct lifetime.
 */
object ThresholdSentry {

    /** Long enough for the home transition to finish before we answer it. */
    private const val RETURN_DELAY_MS = 350L

    /** Two watchers see one departure; only the first should act on it. */
    private const val MIN_GAP_MS = 400L

    // If something on this phone is beating us back to the launcher, the
    // fight costs the user their battery in their pocket. Give up instead.
    private const val RUNAWAY_LIMIT = 10
    private const val RUNAWAY_WINDOW_MS = 5_000L

    @Volatile
    var standing: Boolean = false
        private set

    private val handler = Handler(Looper.getMainLooper())
    private var pending: Runnable? = null

    private var lastReturnAt = 0L
    private var windowStartedAt = 0L
    private var returnsInWindow = 0

    private var launcher: String? = null

    /**
     * The app the user walked out to from the ritual's corner, while they
     * are in it. Non-null means the ritual itself is gone, so going back
     * means opening it again, not just raising the activity.
     */
    @Volatile
    var errandPackage: String? = null
        private set

    fun standUp() {
        standing = true
        errandPackage = null
        windowStartedAt = SystemClock.elapsedRealtime()
        returnsInWindow = 0
    }

    /** Out to one app, and only that app, until the screen goes dark. */
    fun beginErrand(pkg: String) {
        standUp()
        errandPackage = pkg
    }

    fun standDown() {
        standing = false
        errandPackage = null
        cancel()
    }

    fun cancel() {
        pending?.let(handler::removeCallbacks)
        pending = null
    }

    /** The package a home gesture lands on. Resolved once, then cached. */
    fun launcherPackage(context: Context): String? {
        launcher?.let { return it }
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val name = context.packageManager
            .resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)
            ?.activityInfo?.packageName
        launcher = name
        return name
    }

    /**
     * The user left on purpose. Answer after a beat: launching into the
     * middle of the home animation is the one moment Android is most
     * likely to drop the launch on the floor.
     */
    fun scheduleReturn(context: Context) {
        // On an errand the activity is already behind the chosen app; its
        // leave hint means nothing. The accessibility service watches instead.
        if (!standing || errandPackage != null) return
        cancel()
        val app = context.applicationContext
        val run = Runnable {
            pending = null
            returnNow(app)
        }
        pending = run
        handler.postDelayed(run, RETURN_DELAY_MS)
    }

    /** Put the threshold back in front, if it is still owed. */
    fun returnNow(context: Context) {
        if (!standing) return
        // A dark screen is a lock, not a departure - and a lock is the one
        // way out that was always allowed.
        val power = context.getSystemService(PowerManager::class.java)
        if (power?.isInteractive != true) return

        val now = SystemClock.elapsedRealtime()
        if (now - lastReturnAt < MIN_GAP_MS) return
        if (now - windowStartedAt > RUNAWAY_WINDOW_MS) {
            windowStartedAt = now
            returnsInWindow = 0
        }
        if (returnsInWindow >= RUNAWAY_LIMIT) {
            standDown()
            return
        }
        returnsInWindow++
        lastReturnAt = now

        val back = Intent(context, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        )
        // The ritual was popped for the errand: ask for a fresh one, or the
        // user would land on the board with the whole phone behind it.
        if (errandPackage != null) {
            back.putExtra(UnlockService.ROUTE_EXTRA, "ritual")
        }
        runCatching { context.startActivity(back) }
    }
}
