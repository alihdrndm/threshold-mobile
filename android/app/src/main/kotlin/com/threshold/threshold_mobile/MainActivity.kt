package com.threshold.threshold_mobile

import android.app.admin.DevicePolicyManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var pendingRoute: String? = null

    /**
     * The screen went dark. This is the only departure a standing threshold
     * is allowed to die from - and the only one Flutter cannot recognise on
     * its own, because a lock and a home swipe both arrive as `paused`.
     */
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_SCREEN_OFF) return
            ThresholdSentry.standDown()
            channel?.invokeMethod("screenOff", null)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        intent?.getStringExtra(UnlockService.ROUTE_EXTRA)?.let {
            pendingRoute = it
            // Same reason as onNewIntent: read once, never replayed.
            intent.removeExtra(UnlockService.ROUTE_EXTRA)
        }
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "threshold/unlock"
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    // Flutter asks once at startup which door it came
                    // through; the answer is consumed so a rebuild never
                    // replays it.
                    "consumeRoute" -> {
                        result.success(pendingRoute)
                        pendingRoute = null
                    }
                    "hasOverlayPermission" ->
                        result.success(
                            Settings.canDrawOverlays(this@MainActivity)
                        )
                    "requestOverlayPermission" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                        )
                        result.success(null)
                    }
                    "startDoorkeeper" -> {
                        doorPrefs().edit()
                            .putBoolean(UnlockService.KEY_ENABLED, true)
                            .apply()
                        UnlockService.start(this@MainActivity)
                        KeeperJobService.schedule(this@MainActivity)
                        result.success(null)
                    }
                    "stopDoorkeeper" -> {
                        doorPrefs().edit()
                            .putBoolean(UnlockService.KEY_ENABLED, false)
                            .apply()
                        // The keeper would only resurrect a door the user
                        // just closed.
                        KeeperJobService.cancel(this@MainActivity)
                        UnlockService.stop(this@MainActivity)
                        result.success(null)
                    }
                    "doorkeeperEnabled" -> result.success(
                        doorPrefs().getBoolean(UnlockService.KEY_ENABLED, true)
                    )

                    // ---- the threshold stands, and stays standing ----
                    "standUp" -> {
                        ThresholdSentry.standUp()
                        result.success(null)
                    }
                    "standDown" -> {
                        ThresholdSentry.standDown()
                        result.success(null)
                    }

                    // ---- the screen-lock power behind "For nothing" ----
                    "canLock" -> result.success(
                        ThresholdLockService.instance != null
                    )
                    "openLockSettings" -> result.success(
                        launch(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    )
                    "lockNow" -> {
                        // A lock is a legitimate way out, and the backstop
                        // must not chase the user through one - but only a
                        // lock that happened. A failed one leaves the
                        // threshold standing.
                        val locked = lockScreen()
                        if (locked) ThresholdSentry.standDown()
                        result.success(locked)
                    }
                    // ---- the ritual's errand exits ----
                    "openErrand" -> {
                        val pkg = Errands.resolve(
                            this@MainActivity, call.arguments as? String
                        )
                        val intent = pkg?.let {
                            Errands.launchIntent(this@MainActivity, it)
                        }
                        if (pkg == null || intent == null) {
                            result.success(false)
                        } else {
                            ThresholdSentry.beginErrand(pkg)
                            val opened = launch(intent)
                            if (!opened) ThresholdSentry.standDown()
                            result.success(opened)
                        }
                    }
                    // ---- the session's end, on time ----
                    "scheduleCheckin" -> {
                        (call.arguments as? Number)?.toLong()?.let {
                            CheckinAlarm.schedule(this@MainActivity, it)
                        }
                        result.success(null)
                    }
                    "goBack" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    "cancelCheckin" -> {
                        CheckinAlarm.cancel(this@MainActivity)
                        result.success(null)
                    }
                    "appInfo" -> result.success(
                        Errands.info(
                            this@MainActivity, call.arguments as? String
                        )
                    )
                    "listApps" -> result.success(
                        Errands.list(this@MainActivity)
                    )

                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun doorPrefs() =
        getSharedPreferences(UnlockService.PREFS, Context.MODE_PRIVATE)

    private fun dpm() = getSystemService(DevicePolicyManager::class.java)

    private fun admin() = ComponentName(this, LockAdminReceiver::class.java)

    /**
     * Locking, in order of preference.
     *
     * The accessibility shortcut is the whole point of this change: it is
     * the same lock the power button performs, so the fingerprint still
     * opens the phone afterwards. Device admin's lockNow() raises Android's
     * strong-auth flag and forces the PIN - it survives here only as a
     * bridge for an install that has not enabled the service yet, and the
     * moment the service does connect, handBackAdmin takes the grant away
     * and this branch becomes unreachable.
     */
    private fun lockScreen(): Boolean {
        ThresholdLockService.instance?.let { service ->
            if (service.lock()) return true
        }
        if (dpm().isAdminActive(admin())) {
            return runCatching { dpm().lockNow() }.isSuccess
        }
        // Nothing granted. Going home here used to hand the phone over
        // whenever the service had been switched off; the threshold stays
        // up instead and Dart says why.
        return false
    }

    /**
     * The migration, and it runs itself. Once the accessibility lock is
     * standing, device admin has no job left - and holding on to it would
     * keep both the PIN demand and the uninstall friction for nothing.
     */
    private fun handBackAdmin() {
        if (ThresholdLockService.instance == null) return
        if (!dpm().isAdminActive(admin())) return
        runCatching { dpm().removeActiveAdmin(admin()) }
    }

    /// Every outward-facing launch answers honestly: false when nothing on
    /// the phone can handle it, so Dart can say so instead of failing mute.
    private fun launch(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    /**
     * The user reached for home or recents. Android calls this for a
     * deliberate departure and never for a screen lock, which is exactly
     * the distinction Flutter's `paused` cannot make.
     */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        ThresholdSentry.scheduleReturn(this)
    }

    override fun onResume() {
        super.onResume()
        // Back by any means: nothing left to answer.
        ThresholdSentry.cancel()
        // Back from an errand by the back gesture lands here, on the board,
        // with the ritual already popped. The question is still owed. (The
        // gate on the Dart side turns a duplicate route into a no-op.)
        if (ThresholdSentry.errandPackage != null) {
            channel?.invokeMethod("route", "ritual")
        }
        handBackAdmin()
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(screenOff) }
        // No surface, no threshold to hold.
        ThresholdSentry.standDown()
        channel = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(UnlockService.ROUTE_EXTRA)?.let { route ->
            // Consume it: the activity's intent is sticky, and a route left
            // on it replays the ritual on some later engine attach the user
            // never unlocked into.
            intent.removeExtra(UnlockService.ROUTE_EXTRA)
            // The app was already alive: hand the route straight over.
            channel?.invokeMethod("route", route) ?: run {
                pendingRoute = route
            }
        }
    }
}
