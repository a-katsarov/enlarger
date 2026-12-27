# Enlarger for the phone

The mobile version of Enlarger (Flutter, Android): it develops M-Film rolls from the camera's card, read through
a USB card reader, at the full resolution of the RAW files. It is the phone counterpart of the desktop window
(`../desktop/gui`) and develops with the same C++ core (`../core`, the library `libmfdev`, called through
`dart:ffi`), so a frame developed on the phone comes out of the same code as one developed on the computer.

- The card (or any USB drive or SD card with `DCIM`) is opened through Android's Storage Access Framework: you pick
  the drive's root once, and the permission is remembered.
- The prints are saved in `Pictures/Enlarger/NNN-YYYY-MM-DD/`, so they show up in the gallery, in a folder for each
  film the roll is developed as, `NNN-YYYY-MM-DD-portra400` (an album of the gallery), and for each filter and paper,
  `…-hp5__f25`, `…-hp5_on_kodak_ektalure`, `…-hp5__f25_on_kodak_ektalure`. Another film, filter or paper gets its own
  folder, and the same again a new one, `-2` and on: the old prints stay, unless “Replace the old” is chosen by
  “Expose N frames”, for that run only. The rules are the desktop's (`lib/domain/print_dirs.dart`, tested on the cases
  of `../desktop/tests/print_dirs.json`). Prints right in `NNN-YYYY-MM-DD/`, from the versions before this, stay there
  and are read as the film their EXIF names. The RAW copies kept on the phone are in the app's own storage, in
  `M-Film/NNN-YYYY-MM-DD/RAW/`. Rolls still in the older `Pictures/M-Film` are offered to be moved on the first start
  after the update (with the user's yes, through MediaStore: nothing is copied or lost; a print whose name is taken
  stays where it was). “Not now” asks again at the next start, and the settings offer it as well.
- A roll has one contact sheet, beside its prints. When its frames have filters or papers of their own, the prints are
  in several folders and the one sheet for them all is in the roll's folder, `NNN-YYYY-MM-DD-contact.jpg`.
- Developing goes on with the screen locked and in another app: a foreground service (`DevelopService.kt`, type
  `mediaProcessing` on Android 15+, `dataSync` on Android 10 to 14, with a partial wake lock) shows “Developing:
  3 of 12” and “Stop”, which stops after the frame in the developer. If the app's screen is closed for good
  (swiped away), the run ends with it. Android 15+ lets such a service run 6 hours in 24: when they are up, the run
  stops after the frame in the developer, and a notification and the darkroom say why; with the app open, the
  rest can be developed. Play's immediate update (when Play allows no other) does not start while developing or
  copying. On iOS an app may not
  work in the background that long: the screen is kept on, and developing goes on only while the app is in front.
- The film data (`assets/data`) is a link to `../core/data`, shared with the desktop app.

## Screens

The phone follows the “Enlarger” redesign (the mock-ups B1–B8): the start screen with the SD card going into
its slot; the choice of source (every card, a camera on the cable, the rolls on the phone, a folder of your
choice; “Back” returns without reading again); the enlarger itself: the roll as its film's box (a tap lists
the rolls, ⋯ is what the roll can do), the frame as it will come out on paper, the filter, the film and the paper, the
roll's frames with their ticks, the spring timer with − and + (a frame's correction in thirds of a stop, shown as
seconds of exposure: 16 s at ±0; the roll's own correction is added to each frame's), and “Expose N frames”; the choice
of film with its warning, search and sections; developing (the tray, the line with its pegs, the timer, “Stop
after this frame”); and “The lamp is on” with the contact sheet and “Share the sheet”. A tablet keeps the
desktop window's arrangement (`lib/ui/tablet/tablet_screen.dart`): the timer, the filter, the film and the paper in the
right column; in portrait the three go under the frame, as on the phone.

The filter, the film and the paper (`lib/ui/phone/look_rows.dart`) are three rows in the order they work, and the one
place where a filter or a paper is chosen. A switch over them says whom the two are for: the *whole roll*, or *frame by
frame*, where a frame follows the roll but in what it has of its own. *Apply to the whole roll* gives the frame's choice
to all of them, and can be undone; back to the *whole roll* the frames' choices are kept, unused. The filter and the
paper drop a list under their row (in two columns on a phone): a tap chooses at once, for the whole roll the list then closes, frame by frame it
stays for the next frame. The film is always the whole roll's and opens the choice of film. A colour film has no filter,
a slide only its film. On a phone lying down the three rows stand beside the frame. The choice (`lib/domain/look.dart`) is kept in the app's files (`looks.json`), for the last 200
rolls changed.

How films and papers are named (`lib/ui/widgets/similar_to.dart`): each is a profile of Enlarger's own that looks similar to
the product it names, and the app says so. “Similar to” stands as a small caption of its own above the maker and the name, on
the boxes and in the titles; in a sentence it is “like Kodak Portra 400”. The EXIF description of a print is `Enlarger, like
KODAK Portra 400`, with `… through a red filter` (or `… like wet collodion`) after it for a filter and
`… on a paper like KODAK Endura Premier` for another paper; prints that say only `KODAK Portra 400`, made
before 0.4.0, are read as well (`FilmCatalog.byTitle`). An own profile goes by its name alone. A note at the end of the
settings says that the makers have no part in it.

Own profiles (`lib/domain/profiles.dart`, `lib/ui/phone/profile_screen.dart`): a stock film as the base (never
changed itself), optionally an own `.cube` LUT with its input encoding, the box's colours, and grain size and
strength, halation, softness, the white balance (in kelvin, or the base's) and “no grain”, against the base. They
are in the film choice under “Own” and in the settings; they are developed, previewed and put on the contact sheet
through the core's profile keys (`core/include/mfdev.h`). A LUT's memory (`mfdev_lut_check`'s "bytes") is weighed
against the phone's free memory: a warning when it is close, a refusal with the reason when it does not fit, and
`lut_max_size` passed to the core by what is free.

Colour filters (`lib/domain/filters.dart`, `lib/ui/widgets/filter_box.dart`): the filters a black-and-white film can be
shot through, of `../core/data/filters.json`, and *like wet collodion*, which is no filter but another sensitivity to
colours. A filter is a step before the film, asked of the core by the option `filter` (nothing is sent for none, so those
prints are the same as without filters), and the frame through each is developed on its own. Its sleeve is made of the
same cardboard as the papers' boxes (`lib/ui/widgets/board.dart`).

Papers (`lib/domain/papers.dart`, `lib/ui/widgets/paper_box.dart`): the photographic paper a roll is printed on, of
`../core/data/papers.json`. Black-and-white films and colour negatives have papers of their own, a slide has none. The
paper goes to the core as the option `paper` (nothing is sent for the usual paper, so its prints are the same as before).
In the list the frame is developed once and put on every paper by the core's tones (`mfdev_papers`,
`lib/ui/media/paper_prints.dart`). The boxes are one package of our own for all papers, laid out as the films' are, in
colours that recall each maker's (`box` in `papers.json`).

Other makes' cameras (`lib/domain/manual_rolls.dart`): RAW photos on a card that no roll's log names are listed
with the rolls and can be loaded by hand as a roll (a film and up to 36 photos, in the order they were shot). The
roll is kept in the app's files (`manual_rolls.json`; nothing on the card changes), gets the next free number and a
folder `NNN-YYYY-MM-DD`, stays after it is developed and goes with “Take the roll away”. It is developed with the
film's white balance (`film_wb`), M-Film rolls without it.

What depends on the phone's system is behind a channel of its own (`android/app/src/main/kotlin/...`):

- `StorageChannel.kt`: the card through SAF, the prints in the gallery (MediaStore);
- `SystemChannel.kt` (`lib/ui/platform/system.dart`): the app's version, the contact sheet as JPEG, sharing a
  picture, the memory free, what is on the USB port;
- `StoreUpdates.kt`, one per store (`android/app/src/play`, `android/app/src/fdroid`; `lib/ui/updates.dart`): a
  new version;
- `DevelopService.kt` (`lib/ui/platform/develop_service.dart`): developing on with the screen locked;
- `CameraChannel.kt` (`lib/storage/usb_camera.dart`): a camera on a USB cable (OTG), read only, through
  Android's own PTP (`android.mtp.MtpDevice`). Not tried with a camera yet.

New versions come from the store the app was installed from, never as an APK the app downloads itself:

- `play`: Google Play's In-App Updates (`com.google.android.play:app-update`). The app asks the Play app on the
  phone (it needs no permission and no internet of its own); Play downloads the new version while the app is used
  and installs it on the restart the user asks for. Switched off in the settings, it asks nothing.
- `fdroid`: no Google libraries and nothing asked: F-Droid updates the app itself.
- iOS: the App Store updates the app.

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

There are two builds (product flavors), one per store: `play` and `fdroid` (see “Screens” above); every
`flutter run` and `flutter build` names one.

```bash
cd mobile
flutter pub get
flutter run --flavor fdroid                         # on a connected phone or an emulator
flutter build appbundle --release --flavor play     # for Google Play (needs the release key, below)
flutter build apk --release --flavor fdroid         # the release APK without Google libraries
```

The application id is `org.katsarov.enlarger`.

The version is the desktop app's (`../desktop/gui/package.json`): `version` in `pubspec.yaml` is `X.Y.Z+CODE`,
where the build number CODE (Android's `versionCode`) is X × 1 000 000 + Y × 1 000 + Z, so `0.2.0+2000`. It is raised
together with the desktop's for every release; the release run stops when the two differ, and builds with
`--build-name X.Y.Z --build-number CODE` from `package.json`.

### Signing

A release is signed only with the owner's own key; without it the release build stops with a message (it is never
signed with the debug key). The key is made once, kept safe and backed up, and never put in Git:

```bash
keytool -genkeypair -v -keystore ~/keys/enlarger-release.jks -storetype JKS \
  -keyalg RSA -keysize 4096 -validity 10000 -alias enlarger
```

Then `android/key.properties` (Git ignores it) says where it is:

```properties
storeFile=/home/USER/keys/enlarger-release.jks
storePassword=…
keyAlias=enlarger
keyPassword=…
```

or the same in the environment: `ENLARGER_STORE_FILE`, `ENLARGER_STORE_PASSWORD`, `ENLARGER_KEY_ALIAS`,
`ENLARGER_KEY_PASSWORD`. Every later version must be signed with this same key, or Android will not install it
over the earlier one. The builds made so far were signed with a debug key: an app installed from them has to be
uninstalled once before the first build signed with the release key goes on (its settings and the RAW copies in
the app's storage go with it; the prints in the gallery stay).

On GitHub (`../.github/workflows/release.yml`, on a tag `vX.Y.Z`) the `fdroid` APK and the `play` AAB are built,
signed with this key from the repository's secrets `ANDROID_RELEASE_KEYSTORE` (the `.jks` in base64:
`base64 -w0 enlarger-release.jks`), `ANDROID_RELEASE_STORE_PASSWORD`, `ANDROID_RELEASE_KEY_ALIAS` and
`ANDROID_RELEASE_KEY_PASSWORD` (`../desktop/README.md`, *Builds and releases*). The APK goes into the draft release
as `Enlarger-X.Y.Z-android.apk`, in its `SHA256SUMS` and signed with minisign like the desktop packages; the AAB
stays the run's artifact `google-play-aab`, for Google Play, and is never one of the release's files. Without the secrets the run sets `ENLARGER_UNSIGNED_RELEASE=true`, which lets a
release build without the key go on **unsigned** (not signed at all, never with the debug key). Android does not
install an unsigned APK, so such a build is only a check, kept as the run's artifact `android-unsigned-check`: it
goes neither into the release nor into `SHA256SUMS`, the draft's notes say *Android: not built for this release —
signing secrets missing*, and the desktop release goes on without it.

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

`test/python_parity_test.dart` compares the Dart port of the card operations (scan, delete, rewind, putting the last
roll back in the camera) with the
desktop's Python; it runs the Python live when `../desktop/.venv` exists, and otherwise uses the saved results in
`test/fixtures/golden/` (`UPDATE_GOLDENS=1` rewrites them).

`flutter run -t tool/storage_smoke.dart -d <device>` runs a smoke test of the Android storage channel and prints
`SMOKE` lines (`adb logcat | grep SMOKE`).

## License

GPL-3.0-or-later, like the rest of the repository; see the root [README](../README.md) and [LICENSE](../LICENSE). The fonts
are under the SIL Open Font License 1.1: Sofia Sans and Sofia Sans Condensed (`assets/fonts/OFL-SofiaSans.txt`),
Overpass Mono (`assets/fonts/OFL-OverpassMono.txt`) and Oswald, only in the word ENLARGER
(`assets/fonts/OFL-Oswald.txt`). They are static instances, one per weight, of the variable fonts in
[google/fonts](https://github.com/google/fonts) (`ofl/sofiasans`, `ofl/sofiasanscondensed`, `ofl/overpassmono`,
`ofl/oswald`), made with fontTools' `varLib.instancer`; nothing is loaded over the network.
