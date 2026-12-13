// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>

package dev.mfilm.mfilm_enlarger

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    // the card (SAF), drive events and the gallery: lib/storage/android_storage.dart
    private var storage: StorageChannel? = null
    // the screen kept on while developing: lib/ui/platform/screen.dart
    private var screen: ScreenChannel? = null
    // the app's version, JPEG, sharing, a new version's APK, the USB port: lib/ui/platform/system.dart
    private var system: SystemChannel? = null
    // a camera on the USB cable, read only: lib/storage/usb_camera.dart
    private var camera: CameraChannel? = null
    // a new version from the store (play: In-App Updates; fdroid: nothing): lib/ui/updates.dart
    private var updates: StoreUpdates? = null
    // developing on with the screen locked: lib/ui/platform/develop_service.dart
    private var develop: DevelopChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        storage = StorageChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        screen = ScreenChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        system = SystemChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        camera = CameraChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        updates = StoreUpdates(this, flutterEngine.dartExecutor.binaryMessenger)
        develop = DevelopChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        storage?.dispose()
        storage = null
        screen?.dispose()
        screen = null
        system?.dispose()
        system = null
        camera?.dispose()
        camera = null
        updates?.dispose()
        updates = null
        develop?.dispose()
        develop = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (storage?.onActivityResult(requestCode, resultCode, data) == true) return
        if (system?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (storage?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
