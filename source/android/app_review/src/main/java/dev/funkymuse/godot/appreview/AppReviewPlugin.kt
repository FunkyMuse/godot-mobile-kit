package dev.funkymuse.godot.appreview

import android.util.Log
import com.google.android.play.core.review.ReviewInfo
import com.google.android.play.core.review.ReviewManager
import com.google.android.play.core.review.ReviewManagerFactory
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Play In-App Review bridge.
 *
 * Play never tells you whether the card actually appeared — the flow reports
 * success either way, and the quota may silently swallow it. That is why there
 * is no "was it shown" signal: treat [request_review] as fire-and-forget and
 * never gate UI on the result.
 */
class AppReviewPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "GodotAppReview"

        private const val SIGNAL_COMPLETED = "review_flow_completed"
        private const val SIGNAL_FAILED = "review_flow_failed"
    }

    private val reviewManager: ReviewManager by lazy {
        ReviewManagerFactory.create(godot.getActivity()!!.applicationContext)
    }

    /** Pre-warmed by [prepare_review] so the card can open without a network wait. */
    private var cachedReviewInfo: ReviewInfo? = null

    override fun getPluginName(): String = "GodotAppReview"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo(SIGNAL_COMPLETED),
        SignalInfo(SIGNAL_FAILED, String::class.java),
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
     * Warms the review flow ahead of time. Optional — [request_review] loads on
     * demand — but calling this a few seconds before the moment you want the
     * card removes the network round-trip from the critical path.
     */
    @UsedByGodot
    fun prepare_review() {
        if (cachedReviewInfo != null) return
        loadReviewInfo(onLoaded = {}, onFailed = { reason ->
            Log.w(TAG, "prepare_review failed: $reason")
        })
    }

    /**
     * Requests the in-app review card. The OS decides whether to show it.
     * Emits `review_flow_completed` when the flow finishes (shown or not), or
     * `review_flow_failed` if Play could not run it at all.
     */
    @UsedByGodot
    fun request_review() {
        val cached = cachedReviewInfo
        if (cached != null) {
            launchReviewFlow(cached)
            return
        }
        loadReviewInfo(
            onLoaded = { info -> launchReviewFlow(info) },
            onFailed = { reason -> emitOnMain(SIGNAL_FAILED, reason) },
        )
    }

    private fun loadReviewInfo(onLoaded: (ReviewInfo) -> Unit, onFailed: (String) -> Unit) {
        runCatching {
            reviewManager.requestReviewFlow()
                .addOnSuccessListener { info ->
                    cachedReviewInfo = info
                    onLoaded(info)
                }
                .addOnFailureListener { error ->
                    Log.e(TAG, "requestReviewFlow failed", error)
                    onFailed(error.message ?: "request_review_flow_failed")
                }
        }.onFailure { error ->
            Log.e(TAG, "requestReviewFlow threw", error)
            onFailed(error.message ?: "request_review_flow_threw")
        }
    }

    private fun launchReviewFlow(info: ReviewInfo) {
        val activity = getActivity()
        if (activity == null) {
            emitOnMain(SIGNAL_FAILED, "no_activity")
            return
        }
        // A ReviewInfo is single-use regardless of outcome — drop it either way
        // so the next request re-fetches rather than reusing a spent token.
        cachedReviewInfo = null
        runCatching {
            reviewManager.launchReviewFlow(activity, info)
                .addOnSuccessListener { emitOnMain(SIGNAL_COMPLETED) }
                .addOnFailureListener { error ->
                    Log.e(TAG, "launchReviewFlow failed", error)
                    emitOnMain(SIGNAL_FAILED, error.message ?: "launch_review_flow_failed")
                }
        }.onFailure { error ->
            Log.e(TAG, "launchReviewFlow threw", error)
            emitOnMain(SIGNAL_FAILED, error.message ?: "launch_review_flow_threw")
        }
    }
}
