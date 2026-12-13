// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The `fdroid` build: no Google libraries, and nothing to ask; F-Droid updates the app itself
// (lib/ui/updates.dart then offers nothing).
package dev.mfilm.mfilm_enlarger

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class StoreUpdates(activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "mfilm/updates")

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "store" -> result.success("none")
                else -> result.success(null)
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
