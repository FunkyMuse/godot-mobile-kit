package dev.funkymuse.godot.firebase

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.util.Log
import android.view.View
import com.google.firebase.FirebaseApp
import com.google.firebase.analytics.FirebaseAnalytics
import com.google.firebase.crashlytics.FirebaseCrashlytics
import org.godotengine.godot.Dictionary
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Firebase Analytics + Crashlytics for a Godot game.
 *
 * Firebase starts itself from the app's google-services.json (the google-services gradle
 * plugin turns it into resources) and Crashlytics catches Java/Kotlin crashes on its own.
 * This bridge adds what the game has to say: its events, its own errors as non-fatal
 * reports, breadcrumbs and keys for those reports, and when each service may collect.
 *
 * Both services ship OFF (this module's manifest): nothing is collected or sent until the
 * game turns a service on, once it knows the player allows it. Each SDK remembers the last
 * answer across launches.
 */
class FirebasePlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "GodotFirebase"

        // Firebase's own limits: longer values are cut, not rejected.
        private const val PARAM_VALUE_MAX = 100
        private const val USER_PROPERTY_MAX = 36

        // IAB TCF v2: what a consent platform (e.g. Google's UMP form) stores on the device.
        private const val TCF_GDPR_APPLIES = "IABTCF_gdprApplies"
        private const val TCF_PURPOSE_CONSENTS = "IABTCF_PurposeConsents"
    }

    // Crashlytics only takes a collection change at the next launch, and anything recorded
    // meanwhile would still be sent later. So the bridge holds the current answer itself and
    // drops crash-side calls while it is off.
    @Volatile private var crashReporting = false

    override fun onMainCreate(activity: Activity?): View? {
        crashlytics()?.let {
            crashReporting = it.isCrashlyticsCollectionEnabled()
            // Off at launch: whatever was recorded while it was off (the rest of an opted-out
            // session, or a build that never turned it on) is dropped, never sent later.
            if (!crashReporting) it.deleteUnsentReports()
        }
        return null
    }

    override fun getPluginName(): String = "GodotFirebase"

    // Firebase starts only when the game's gradle build applied google-services.json (the
    // google-services + Crashlytics gradle plugins). Without it every getInstance() throws, so
    // each call checks first and the bridge no-ops instead of crashing the game.
    private fun configured(): Boolean {
        val context = getActivity()?.applicationContext ?: return false
        return FirebaseApp.getApps(context).isNotEmpty()
    }

    private fun analytics(): FirebaseAnalytics? {
        if (!configured()) return null
        return getActivity()?.applicationContext?.let { FirebaseAnalytics.getInstance(it) }
    }

    private fun crashlytics(): FirebaseCrashlytics? {
        if (!configured()) return null
        return runCatching { FirebaseCrashlytics.getInstance() }
            .onFailure { Log.e(TAG, "Crashlytics unavailable", it) }
            .getOrNull()
    }

    /** True once Firebase started (the app was built with its config); false = every call no-ops. */
    @UsedByGodot
    fun is_configured(): Boolean = configured()

    /**
     * Turns Analytics on or off (and its storage consent with it). Off also resets this
     * install's Analytics id and data, so turning it back on starts a stranger.
     */
    @UsedByGodot
    fun set_analytics_enabled(enabled: Boolean) {
        analytics()?.let {
            it.setAnalyticsCollectionEnabled(enabled)
            val status = if (enabled) FirebaseAnalytics.ConsentStatus.GRANTED else FirebaseAnalytics.ConsentStatus.DENIED
            it.setConsent(mapOf(FirebaseAnalytics.ConsentType.ANALYTICS_STORAGE to status))
            if (!enabled) it.resetAnalyticsData()
        }
    }

    /**
     * Turns crash reporting on or off. On sends what was kept while it was off this session;
     * off stops the game's own reports at once and drops the SDK's leftovers at the next launch.
     */
    @UsedByGodot
    fun set_crash_reporting_enabled(enabled: Boolean) {
        crashlytics()?.let {
            crashReporting = enabled
            it.setCrashlyticsCollectionEnabled(enabled)
            if (enabled) it.sendUnsentReports() else it.deleteUnsentReports()
        }
    }

    /**
     * The consent the player gave for TCF purpose [purpose] (1 = store or read information on
     * the device) in a consent form such as Google's UMP: 1 granted, 0 refused, -1 when the
     * device holds no GDPR answer (GDPR does not apply, or no form has run).
     */
    @UsedByGodot
    fun get_tcf_purpose_consent(purpose: Int): Int {
        val context = getActivity()?.applicationContext ?: return -1
        val prefs = context.getSharedPreferences(context.packageName + "_preferences", Context.MODE_PRIVATE)
        val applies = runCatching { prefs.getInt(TCF_GDPR_APPLIES, -1) }.getOrDefault(-1)
        if (applies != 1) return -1
        val consents = runCatching { prefs.getString(TCF_PURPOSE_CONSENTS, "") ?: "" }.getOrDefault("")
        return if (purpose in 1..consents.length && consents[purpose - 1] == '1') 1 else 0
    }

    /** Logs Analytics event [name]. Values: String, int, float or bool (sent as 0/1). */
    @UsedByGodot
    fun log_event(name: String, params: Dictionary) {
        val bundle = Bundle()
        for ((key, value) in params) {
            when (value) {
                is String -> bundle.putString(key, value.take(PARAM_VALUE_MAX))
                is Boolean -> bundle.putLong(key, if (value) 1L else 0L)
                is Int -> bundle.putLong(key, value.toLong())
                is Long -> bundle.putLong(key, value)
                is Float -> bundle.putDouble(key, value.toDouble())
                is Double -> bundle.putDouble(key, value)
                null -> Unit
                else -> bundle.putString(key, value.toString().take(PARAM_VALUE_MAX))
            }
        }
        analytics()?.logEvent(name, bundle)
    }

    /** Sets Analytics user property [name] (an audience / filter in the console). */
    @UsedByGodot
    fun set_user_property(name: String, value: String) {
        analytics()?.setUserProperty(name, value.take(USER_PROPERTY_MAX))
    }

    /**
     * Records a game error as a Crashlytics non-fatal. [stack] holds the script frames as
     * "file:line in function", innermost first; they become the report's stack trace, so the
     * console groups the same error from every player into one issue.
     */
    @UsedByGodot
    fun record_error(where: String, message: String, stack: Array<String>) {
        val error = GodotScriptError("$message ($where)")
        val frames = stack.map(::toFrame)
        error.stackTrace = if (frames.isEmpty()) arrayOf(toFrame(where)) else frames.toTypedArray()
        if (crashReporting) crashlytics()?.recordException(error)
    }

    /** Adds a breadcrumb: the last lines logged before a crash or error ride along in its report. */
    @UsedByGodot
    fun log(message: String) {
        if (crashReporting) crashlytics()?.log(message)
    }

    /** Sets a key shown on every later crash or error report (e.g. the floor being played). */
    @UsedByGodot
    fun set_custom_key(key: String, value: String) {
        if (crashReporting) crashlytics()?.setCustomKey(key, value)
    }

    // "player.gd:42 in _die" → a stack frame Crashlytics can group on.
    private fun toFrame(frame: String): StackTraceElement {
        val match = Regex("""^(.*?):(\d+) in (.*)$""").find(frame)
        return if (match != null) {
            val (file, line, function) = match.destructured
            StackTraceElement(file.substringBeforeLast('.'), function, file, line.toInt())
        } else {
            StackTraceElement("GDScript", frame, null, -1)
        }
    }

    /** A GDScript error carried as a non-fatal. Named so the console reads as what it is. */
    class GodotScriptError(message: String) : Exception(message)
}
