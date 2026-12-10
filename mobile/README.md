# Enlarger for the phone

The mobile version of Enlarger (Flutter, Android): it develops M-Film rolls from the camera's card, read through
a USB card reader, at the full resolution of the RAW files. It is the phone counterpart of the desktop window
(`../desktop/gui`) and develops with the same C++ core (`../core`, the library `libmfdev`, called through
`dart:ffi`), so a frame developed on the phone comes out of the same code as one developed on the computer.

- The card (or any USB drive or SD card with `DCIM`) is opened through Android's Storage Access Framework: you pick
  the drive's root once, and the permission is remembered.
- The prints are saved in `Pictures/M-Film/NNN-YYYY-MM-DD/`, so they show up in the gallery. The RAW copies kept on
  the phone are in the app's own storage, in `M-Film/NNN-YYYY-MM-DD/RAW/`.
- The film data (`assets/data`) is a link to `../core/data`, shared with the desktop app.

## Languages

The app is in English by default. Bulgarian is picked automatically when the device's language is Bulgarian, or it
can be chosen in Settings → Language.

## Requirements

- Flutter (the Dart SDK `^3.14.2`, see `pubspec.yaml`); the scripts look for it in
  `~/development/flutter/bin/flutter`, or use `flutter` from `PATH`, or the path in `FLUTTER`.
- The Android SDK with NDK `30.0.16248370` and CMake `4.1.2` (set in `android/app/build.gradle.kts`), and JDK 17.
- The native core is built by Gradle from `../core/CMakeLists.txt` for `arm64-v8a` and `x86_64` only (64-bit,
  16 KB page aligned).

## Build and run

```bash
cd mobile
flutter pub get
flutter run                      # on a connected phone or an emulator
flutter build apk --release      # the release APK
```

The application id is `dev.mfilm.mfilm_enlarger`. The release build is currently signed with the debug keys
(`android/app/build.gradle.kts`).

## Tests

```bash
flutter test                     # the Dart and widget tests (test/)
tools/test_engine_host.sh        # builds the core for this computer (core/tools/build_host.sh) and runs the
                                 # Dart FFI engine test against it (test_native/native_engine_test.dart);
                                 # MFDEV_TEST_RAW=/path/to/file.CR2 picks another RAW
tools/emulator_check.sh OUTDIR RAW.CR2 [RAW2.CR2 ...] [-- '{"film": "portra800", "half": false}']
                                 # develops the RAW files on a connected phone or emulator (ANDROID_SERIAL picks
                                 # the device) and compares the prints with the host build; this replaces the
                                 # app's UI with a debug entry point until the normal app is installed again
```

`test/python_parity_test.dart` compares the Dart port of the card operations (scan, delete, rewind) with the
desktop's Python; it runs the Python live when `../desktop/.venv` exists, and otherwise uses the saved results in
`test/fixtures/golden/` (`UPDATE_GOLDENS=1` rewrites them).

`flutter run -t tool/storage_smoke.dart -d <device>` runs a smoke test of the Android storage channel and prints
`SMOKE` lines (`adb logcat | grep SMOKE`).

## License

GPL-3.0-or-later, like the rest of the repository; see the root [README](../README.md) and [LICENSE](../LICENSE). The fonts
(Fira Sans, Oswald) are under the SIL Open Font License 1.1 (`assets/fonts/OFL.txt`).
