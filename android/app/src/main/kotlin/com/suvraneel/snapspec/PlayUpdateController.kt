package com.suvraneel.snapspec

import android.app.Activity
import android.content.Intent
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges Google Play's native In-App Update API to Dart on "snapspec/update".
 * Degrades cleanly if the app was sideloaded or Play Services are unavailable.
 */
class PlayUpdateController(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL).also {
        it.setMethodCallHandler(this)
    }
    private val manager: AppUpdateManager by lazy {
        AppUpdateManagerFactory.create(activity)
    }
    private var pendingResult: MethodChannel.Result? = null
    private var listenerRegistered = false

    private val installListener = InstallStateUpdatedListener { state ->
        if (activity.isDestroyed || activity.isFinishing) return@InstallStateUpdatedListener
        activity.runOnUiThread {
            try {
                channel.invokeMethod(
                    "onInstallStatus",
                    mapOf(
                        "status" to state.installStatus(),
                        "bytesDownloaded" to state.bytesDownloaded(),
                        "totalBytesToDownload" to state.totalBytesToDownload(),
                    ),
                )
            } catch (_: Exception) {
                // Engine may already be detaching.
            }
            if (state.installStatus() == InstallStatus.INSTALLED ||
                state.installStatus() == InstallStatus.FAILED ||
                state.installStatus() == InstallStatus.CANCELED
            ) {
                unregisterListener()
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkUpdate" -> handleCheckUpdate(result)
            "startImmediateUpdate" -> handleStartUpdate(AppUpdateType.IMMEDIATE, result)
            "startFlexibleUpdate" -> handleStartUpdate(AppUpdateType.FLEXIBLE, result)
            "completeUpdate" -> handleCompleteUpdate(result)
            else -> result.notImplemented()
        }
    }

    private fun handleCheckUpdate(result: MethodChannel.Result) {
        try {
            manager.appUpdateInfo
                .addOnSuccessListener { info ->
                    if (info.installStatus() == InstallStatus.DOWNLOADING ||
                        info.installStatus() == InstallStatus.INSTALLING
                    ) {
                        registerListener()
                    }
                    result.success(serializeInfo(info))
                }
                .addOnFailureListener { e ->
                    result.success(
                        mapOf(
                            "playAvailable" to false,
                            "available" to false,
                            "error" to (e.message ?: "unavailable"),
                        ),
                    )
                }
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "playAvailable" to false,
                    "available" to false,
                    "error" to (e.message ?: "unavailable"),
                ),
            )
        }
    }

    private fun handleStartUpdate(updateType: Int, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.success(false)
            return
        }
        try {
            manager.appUpdateInfo
                .addOnSuccessListener { info ->
                    val availability = info.updateAvailability()
                    val canStart = availability == UpdateAvailability.UPDATE_AVAILABLE ||
                        (updateType == AppUpdateType.IMMEDIATE &&
                            availability == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS)
                    if (!canStart || !info.isUpdateTypeAllowed(updateType)) {
                        result.success(false)
                        return@addOnSuccessListener
                    }
                    if (updateType == AppUpdateType.FLEXIBLE) {
                        registerListener()
                    }
                    pendingResult = result
                    try {
                        // MainActivity extends FlutterActivity (not ComponentActivity), so the
                        // Activity + requestCode overload integrates with onActivityResult cleanly
                        // without migrating the app host to FlutterFragmentActivity.
                        @Suppress("DEPRECATION")
                        val started = manager.startUpdateFlowForResult(
                            info,
                            activity,
                            AppUpdateOptions.defaultOptions(updateType),
                            REQUEST_CODE_UPDATE,
                        )
                        if (!started) {
                            pendingResult = null
                            if (updateType == AppUpdateType.FLEXIBLE) {
                                unregisterListener()
                            }
                            result.success(false)
                        }
                    } catch (_: Exception) {
                        pendingResult = null
                        if (updateType == AppUpdateType.FLEXIBLE) {
                            unregisterListener()
                        }
                        result.success(false)
                    }
                }
                .addOnFailureListener {
                    result.success(false)
                }
        } catch (_: Exception) {
            pendingResult = null
            result.success(false)
        }
    }

    private fun handleCompleteUpdate(result: MethodChannel.Result) {
        try {
            manager.completeUpdate()
                .addOnSuccessListener { result.success(true) }
                .addOnFailureListener { result.success(false) }
        } catch (_: Exception) {
            result.success(false)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, @Suppress("UNUSED_PARAMETER") data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_UPDATE) return false
        val pending = pendingResult
        pendingResult = null
        val accepted = resultCode == Activity.RESULT_OK
        if (!accepted) {
            unregisterListener()
        }
        pending?.success(accepted)
        return true
    }

    private fun registerListener() {
        if (listenerRegistered) return
        try {
            manager.registerListener(installListener)
            listenerRegistered = true
        } catch (_: Exception) {
        }
    }

    private fun unregisterListener() {
        if (!listenerRegistered) return
        try {
            manager.unregisterListener(installListener)
        } catch (_: Exception) {
        } finally {
            listenerRegistered = false
        }
    }

    fun dispose() {
        val pending = pendingResult
        pendingResult = null
        try {
            pending?.success(false)
        } catch (_: Exception) {
            // Channel may already be detached during activity teardown.
        }
        unregisterListener()
        channel.setMethodCallHandler(null)
    }

    private fun serializeInfo(info: AppUpdateInfo): Map<String, Any?> {
        val availability = info.updateAvailability()
        return mapOf(
            "playAvailable" to true,
            "available" to (availability == UpdateAvailability.UPDATE_AVAILABLE),
            "developerTriggeredInProgress" to
                (availability == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS),
            "immediateAllowed" to info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE),
            "flexibleAllowed" to info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE),
            "installStatus" to info.installStatus(),
            "availableVersionCode" to info.availableVersionCode(),
            "updatePriority" to info.updatePriority(),
            "stalenessDays" to info.clientVersionStalenessDays(),
        )
    }

    companion object {
        const val CHANNEL = "snapspec/update"
        private const val REQUEST_CODE_UPDATE = 9104
    }
}
