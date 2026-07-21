package dev.funkymuse.godot.appupdate

import android.app.Activity
import android.content.Intent
import android.util.Log
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import org.godotengine.godot.Dictionary
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Play In-App Update bridge.
 *
 * Two flows, both started from a cached [AppUpdateInfo] that [check_for_update]
 * must produce first:
 *  - **immediate** — blocking fullscreen Play UI, Play restarts the app itself.
 *  - **flexible** — downloads in the background; the game calls
 *    [complete_flexible_update] once `update_state_changed` reports DOWNLOADED.
 *
 * The status ints mirror the shared `GodotAppUpdate.Status` enum in GDScript —
 * change one, change both.
 */
class AppUpdatePlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "GodotAppUpdate"

        /** Matches k-kmp's UpdateManager.DEFAULT_REQUEST_CODE. */
        private const val UPDATE_REQUEST_CODE = 33

        private const val SIGNAL_CHECK_COMPLETED = "update_check_completed"
        private const val SIGNAL_CHECK_FAILED = "update_check_failed"
        private const val SIGNAL_STATE_CHANGED = "update_state_changed"
        private const val SIGNAL_FLOW_RESULT = "update_flow_result"
        private const val SIGNAL_FLOW_FAILED = "update_flow_failed"

        // Kept in sync with GodotAppUpdate.Status in addons/godot_mobile_kit/app_update.gd
        private const val STATUS_UNKNOWN = 0
        private const val STATUS_PENDING = 1
        private const val STATUS_DOWNLOADING = 2
        private const val STATUS_DOWNLOADED = 3
        private const val STATUS_INSTALLING = 4
        private const val STATUS_INSTALLED = 5
        private const val STATUS_FAILED = 6
        private const val STATUS_CANCELED = 7
    }

    private val appUpdateManager: AppUpdateManager by lazy {
        AppUpdateManagerFactory.create(godot.getActivity()!!.applicationContext)
    }

    private var cachedUpdateInfo: AppUpdateInfo? = null
    private var installListener: InstallStateUpdatedListener? = null

    override fun getPluginName(): String = "GodotAppUpdate"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo(SIGNAL_CHECK_COMPLETED, Dictionary::class.java),
        SignalInfo(SIGNAL_CHECK_FAILED, String::class.java),
        SignalInfo(SIGNAL_STATE_CHANGED, Dictionary::class.java),
        SignalInfo(SIGNAL_FLOW_RESULT, Integer::class.javaObjectType),
        SignalInfo(SIGNAL_FLOW_FAILED, String::class.java),
    )

    private fun emitOnMain(name: String, vararg args: Any?) {
        val activity = getActivity()
        if (activity == null) {
            Log.e(TAG, "Activity is null, dropping signal $name")
            return
        }
        activity.runOnUiThread { emitSignal(name, *args) }
    }

    /**
     * Asks Play whether a newer version is live. Always emits
     * `update_check_completed` on success — inspect `available` in the payload
     * rather than assuming the signal means there is an update.
     */
    @UsedByGodot
    fun check_for_update() {
        runCatching {
            appUpdateManager.appUpdateInfo
                .addOnSuccessListener { info ->
                    cachedUpdateInfo = info
                    emitOnMain(SIGNAL_CHECK_COMPLETED, describe(info))
                }
                .addOnFailureListener { error ->
                    Log.e(TAG, "appUpdateInfo failed", error)
                    emitOnMain(SIGNAL_CHECK_FAILED, error.message ?: "update_check_failed")
                }
        }.onFailure { error ->
            Log.e(TAG, "appUpdateInfo threw", error)
            emitOnMain(SIGNAL_CHECK_FAILED, error.message ?: "update_check_threw")
        }
    }

    private fun describe(info: AppUpdateInfo): Dictionary {
        val available = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE
        val dict = Dictionary()
        dict["available"] = available
        dict["version_code"] = info.availableVersionCode().toLong()
        dict["priority"] = info.updatePriority()
        // Null until Play has been tracking staleness for this user; -1 reads as
        // "unknown" in GDScript without needing a null check.
        dict["staleness_days"] = info.clientVersionStalenessDays() ?: -1
        dict["total_bytes"] = info.totalBytesToDownload()
        dict["install_status"] = info.installStatus().toKitStatus()
        dict["immediate_allowed"] = info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)
        dict["flexible_allowed"] = info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)
        // Play exposes no release notes; the field exists so the GDScript payload
        // has the same shape on both platforms (iOS fills it from the lookup API).
        dict["release_notes"] = ""
        dict["version_name"] = ""
        return dict
    }

    /** Blocking fullscreen flow. Play installs and restarts the app itself. */
    @UsedByGodot
    fun start_immediate_update() {
        startFlow(AppUpdateType.IMMEDIATE)
    }

    /** Background download; call [complete_flexible_update] once DOWNLOADED. */
    @UsedByGodot
    fun start_flexible_update() {
        startFlow(AppUpdateType.FLEXIBLE)
    }

    private fun startFlow(type: Int) {
        val info = cachedUpdateInfo
        if (info == null) {
            emitOnMain(SIGNAL_FLOW_FAILED, "no_update_info")
            return
        }
        val activity = getActivity()
        if (activity == null) {
            emitOnMain(SIGNAL_FLOW_FAILED, "no_activity")
            return
        }
        if (!info.isUpdateTypeAllowed(type)) {
            emitOnMain(SIGNAL_FLOW_FAILED, "update_type_not_allowed")
            return
        }

        // Only the flexible flow reports progress; the immediate flow owns the
        // screen until Play restarts us, so a listener there would never fire.
        if (type == AppUpdateType.FLEXIBLE) {
            registerInstallListener()
        }

        runCatching {
            appUpdateManager.startUpdateFlowForResult(
                info,
                activity,
                AppUpdateOptions.defaultOptions(type),
                UPDATE_REQUEST_CODE,
            )
        }.onFailure { error ->
            Log.e(TAG, "startUpdateFlowForResult threw", error)
            unregisterInstallListener()
            emitOnMain(SIGNAL_FLOW_FAILED, error.message ?: "start_update_flow_threw")
        }
    }

    /** Restarts the app to install a flexible update that finished downloading. */
    @UsedByGodot
    fun complete_flexible_update() {
        runCatching {
            appUpdateManager.completeUpdate()
        }.onFailure { error ->
            Log.e(TAG, "completeUpdate threw", error)
            emitOnMain(SIGNAL_FLOW_FAILED, error.message ?: "complete_update_threw")
        }
    }

    private fun registerInstallListener() {
        if (installListener != null) return
        val listener = InstallStateUpdatedListener { state ->
            val dict = Dictionary()
            dict["status"] = state.installStatus().toKitStatus()
            dict["bytes_downloaded"] = state.bytesDownloaded()
            dict["total_bytes"] = state.totalBytesToDownload()
            dict["error_code"] = state.installErrorCode()
            emitOnMain(SIGNAL_STATE_CHANGED, dict)

            // Terminal states: stop listening so a later flow starts clean.
            when (state.installStatus()) {
                InstallStatus.INSTALLED, InstallStatus.FAILED, InstallStatus.CANCELED ->
                    unregisterInstallListener()
            }
        }
        installListener = listener
        appUpdateManager.registerListener(listener)
    }

    private fun unregisterInstallListener() {
        installListener?.let { appUpdateManager.unregisterListener(it) }
        installListener = null
    }

    override fun onMainActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != UPDATE_REQUEST_CODE) return
        // RESULT_OK / RESULT_CANCELED / ActivityResult.RESULT_IN_APP_UPDATE_FAILED (1)
        if (resultCode != Activity.RESULT_OK) {
            unregisterInstallListener()
        }
        emitOnMain(SIGNAL_FLOW_RESULT, resultCode)
    }

    override fun onMainDestroy() {
        unregisterInstallListener()
        super.onMainDestroy()
    }

    private fun Int.toKitStatus(): Int = when (this) {
        InstallStatus.PENDING -> STATUS_PENDING
        InstallStatus.DOWNLOADING -> STATUS_DOWNLOADING
        InstallStatus.DOWNLOADED -> STATUS_DOWNLOADED
        InstallStatus.INSTALLING -> STATUS_INSTALLING
        InstallStatus.INSTALLED -> STATUS_INSTALLED
        InstallStatus.FAILED -> STATUS_FAILED
        InstallStatus.CANCELED -> STATUS_CANCELED
        else -> STATUS_UNKNOWN
    }
}
