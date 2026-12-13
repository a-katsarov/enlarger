// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>

import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key (the owner's, made once with keytool; README “Signing”): android/key.properties, which Git
// ignores, or the environment. Without it a release build stops: it is never signed with the debug key.
// ENLARGER_UNSIGNED_RELEASE=true lets it go on unsigned instead (no key at all, not the debug key): GitHub's
// release run without the key's secrets (.github/workflows/release.yml), so the desktop release is not held up.
val keyProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.isFile) f.inputStream().use { load(it) }
}
fun releaseKey(name: String, env: String): String? = keyProperties.getProperty(name) ?: System.getenv(env)
val releaseStore = releaseKey("storeFile", "ENLARGER_STORE_FILE")
val releaseStorePassword = releaseKey("storePassword", "ENLARGER_STORE_PASSWORD")
val releaseKeyAlias = releaseKey("keyAlias", "ENLARGER_KEY_ALIAS")
val releaseKeyPassword = releaseKey("keyPassword", "ENLARGER_KEY_PASSWORD")
val hasReleaseKey = listOf(releaseStore, releaseStorePassword, releaseKeyAlias, releaseKeyPassword).all { !it.isNullOrBlank() }
val unsignedReleaseAllowed = System.getenv("ENLARGER_UNSIGNED_RELEASE") == "true"

android {
    namespace = "dev.mfilm.mfilm_enlarger"
    compileSdk = flutter.compileSdkVersion
    // the developing core (core/, LibRaw + the darkroom, shared with the desktop app) is built with this NDK
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.mfilm.mfilm_enlarger"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // native developing core: 64-bit ABIs only, 16 KB page aligned (core/CMakeLists.txt).
        // The Flutter Gradle plugin has already put its default list (armeabi-v7a too) here.
        ndk {
            abiFilters.clear()
            abiFilters += listOf("arm64-v8a", "x86_64")
        }
        externalNativeBuild {
            cmake {
                arguments += listOf("-DANDROID_STL=c++_static")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("../../../core/CMakeLists.txt")
            version = "4.1.2"
        }
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(releaseStore!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // the owner's key only; without it the release tasks stop (below), or with ENLARGER_UNSIGNED_RELEASE
            // they make an unsigned package
            signingConfig = signingConfigs.findByName("release")
        }
    }

    // Where the new versions come from: `play` asks Google Play (In-App Updates, android/app/src/play);
    // `fdroid` has no Google libraries and asks nothing: F-Droid updates the app itself (android/app/src/fdroid).
    // flutter run / build --flavor play | fdroid
    flavorDimensions += "store"
    productFlavors {
        create("play") { dimension = "store" }
        create("fdroid") { dimension = "store" }
    }
}

dependencies {
    // Google Play's In-App Updates: talks to the Play app on the phone, needs no permission of the app's own
    "playImplementation"("com.google.android.play:app-update:2.1.0")
}

gradle.taskGraph.whenReady {
    val release = allTasks.any { t ->
        t.project == project && t.name.endsWith("Release") &&
            (t.name.startsWith("assemble") || t.name.startsWith("bundle") || t.name.startsWith("package"))
    }
    if (release && !hasReleaseKey && unsignedReleaseAllowed) {
        logger.warn("No release key, and ENLARGER_UNSIGNED_RELEASE=true: the release package is NOT signed.")
    } else if (release && !hasReleaseKey) {
        throw GradleException(
            "No release key: put storeFile, storePassword, keyAlias and keyPassword in android/key.properties " +
                "(or ENLARGER_STORE_FILE, ENLARGER_STORE_PASSWORD, ENLARGER_KEY_ALIAS, ENLARGER_KEY_PASSWORD); " +
                "see mobile/README.md, Signing. A release is never signed with the debug key."
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
