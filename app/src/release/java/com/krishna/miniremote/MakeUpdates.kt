package com.krishna.miniremote

import android.app.Activity
import android.content.Context
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability

/** Call while [activity] is being created. [onReady]: a new version is downloaded and waits for a restart. */
fun makeUpdates(activity: ComponentActivity, onReady: () -> Unit): AppUpdates? = PlayUpdates(activity, onReady)

/**
 * Google Play's own in-app updates: Play asks, downloads and checks the new version while the
 * remote stays usable, then it opens after a restart. Each version is offered once; Play's normal
 * automatic updates still bring it to anyone who says no. Without Google Play, nothing happens.
 */
private class PlayUpdates(private val activity: ComponentActivity, private val onReady: () -> Unit) : AppUpdates {
    private val manager = AppUpdateManagerFactory.create(activity)
    private val prefs = activity.getSharedPreferences("updates", Context.MODE_PRIVATE)
    private var checking = false

    private val ask = activity.registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        // Anything but a yes or a no is a failure: offer it again next time.
        if (r.resultCode != Activity.RESULT_OK && r.resultCode != Activity.RESULT_CANCELED) prefs.edit().remove("offered").apply()
    }
    private val listener = InstallStateUpdatedListener { s -> if (s.installStatus() == InstallStatus.DOWNLOADED) onReady() }

    init { manager.registerListener(listener) }

    override fun check() {
        if (checking) return
        checking = true
        manager.appUpdateInfo
            .addOnCompleteListener { checking = false }
            .addOnSuccessListener { info ->
                val code = info.availableVersionCode()
                if (info.installStatus() == InstallStatus.DOWNLOADED) onReady()
                else if (info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE && info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE) &&
                    prefs.getInt("offered", 0) != code && !activity.isFinishing && !activity.isDestroyed
                ) runCatching {
                    if (manager.startUpdateFlowForResult(info, ask, AppUpdateOptions.defaultOptions(AppUpdateType.FLEXIBLE)))
                        prefs.edit().putInt("offered", code).apply()
                }
            }
    }

    override fun install() { manager.completeUpdate() }

    override fun close() = manager.unregisterListener(listener)
}
