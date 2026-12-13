// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A new version from Google Play (the `play` build): Play's In-App Updates, lib/ui/updates.dart. The app asks
// the Play app on the phone (no permission of its own, no internet of its own); Play downloads the new version
// while the app is used (a flexible update) and installs it when the user restarts into it.
package dev.mfilm.mfilm_enlarger

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class StoreUpdates(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        private const val REQ_UPDATE = 4711
    }

    private val channel = MethodChannel(messenger, "mfilm/updates")
    private val manager = AppUpdateManagerFactory.create(activity)
    private val listener = InstallStateUpdatedListener { state ->
        if (state.installStatus() == InstallStatus.DOWNLOADED) channel.invokeMethod("downloaded", null)
    }

    init {
        manager.registerListener(listener)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "store" -> result.success("play")
                "check" -> manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        result.success(mapOf(
                            "available" to (info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE ||
                                info.installStatus() == InstallStatus.DOWNLOADED),
                            "downloaded" to (info.installStatus() == InstallStatus.DOWNLOADED),
                            "versionCode" to info.availableVersionCode(),
                        ))
                    }
                    .addOnFailureListener { result.success(null) }
                "update" -> manager.appUpdateInfo
                    .addOnSuccessListener { info ->
                        val flexible = info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)
                        // the immediate update takes the whole screen and restarts the app: not while developing
                        // (flexibleOnly), the window says so
                        if (!flexible && call.argument<Boolean>("flexibleOnly") == true) {
                            result.success("later")
                            return@addOnSuccessListener
                        }
                        val type = if (flexible) AppUpdateType.FLEXIBLE else AppUpdateType.IMMEDIATE
                        val ok = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE && info.isUpdateTypeAllowed(type) &&
                            runCatching {
                                manager.startUpdateFlowForResult(info, activity, AppUpdateOptions.newBuilder(type).build(), REQ_UPDATE)
                            }.getOrDefault(false)
                        result.success(ok)
                    }
                    .addOnFailureListener { result.success(false) }
                "complete" -> {
                    manager.completeUpdate()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        manager.unregisterListener(listener)
        channel.setMethodCallHandler(null)
    }
}
