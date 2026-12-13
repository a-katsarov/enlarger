// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app's settings: those of the desktop window (gui/main.js DEFAULTS, the settings drawer and the
// develop drawer), kept in a JSON file.
import 'dart:convert';
import 'dart:io';

class EnlargerSettings {
  /// JPEG quality (develop.py --quality), 70..100.
  final int quality;

  /// Half size each way, 2592 × 1728, as the camera's Large (develop.py --half): “Size: Half”.
  final bool half;

  // No exposure here: each frame has its own (Selection.ev). An 'ev' kept by an older version is dropped
  // when the settings are read, so nothing develops with a hidden offset.

  /// LibRaw's demosaicing: AHD, DHT, AAHD, VNG, PPG, LINEAR.
  final String demosaic;

  /// “Dust and hairs” (develop.py --dust).
  final bool dust;

  /// “Film border” (develop.py --border).
  final bool border;

  /// “Date stamp” (develop.py --date).
  final bool date;

  /// “Keep a copy on the computer” (here: on the phone): each RAW developed and the roll's log are copied to the
  /// roll's folder, RAW/, first, and developed from the copy, so the card is read once (develop.py
  /// --keep-raw).
  final bool keepRaw;

  /// The size of the prints in the tray: 's' Small (160), 'm' Medium (260), 'l' Large (420).
  final String thumbSize;

  /// The app's language: 'system' (the phone's: Bulgarian if it is Bulgarian, else English), 'en' or 'bg'.
  final String language;

  /// How hard the phone works while developing: 'light', 'medium' or 'fast' (the desktop's settings.speed);
  /// 'medium' unless chosen (the owner's decision of 12.12.2026).
  /// The phone develops one frame at a time; the speed is how many of its cores the core's own threads use
  /// ([threadsFor]): fewer keep it cooler and leave the battery more.
  final String speed;

  /// “Contact sheet”: after a roll is developed, one JPEG with all its prints, their numbers and the film
  /// and the date, in the roll's folder (the desktop's settings.contactSheet).
  final bool contactSheet;

  /// Look for a new version when the app opens (the desktop's settings.updates).
  final bool updates;

  // The desktop's `out` (where the prints go) is the library's fixed place on the phone
  // (RollLibrary.displayPath).

  const EnlargerSettings({
    this.quality = 95,
    this.half = false,
    this.demosaic = 'AHD',
    this.dust = false,
    this.border = false,
    this.date = false,
    this.keepRaw = false,
    this.thumbSize = 's',
    this.language = 'system',
    this.speed = 'medium',
    this.contactSheet = false,
    this.updates = true,
  });

  static const demosaics = ['AHD', 'DHT', 'AAHD', 'VNG', 'PPG', 'LINEAR'];

  /// The tray's print sizes: key -> pixels, as app.js THUMB_SIZES (the UI names them).
  static const thumbSizes = {'s': 160, 'm': 260, 'l': 420};

  /// The languages to choose from ('system': the phone's).
  static const languages = ['system', 'en', 'bg'];

  /// The speeds to choose from, lightest first.
  static const speeds = ['light', 'medium', 'fast'];

  /// The core's threads for [speed] on a phone with [cores] cores: a quarter or half of them (the core uses
  /// at most 8), or 0 for 'fast': as many as the core takes by itself.
  static int threadsFor(String speed, int cores) {
    final n = (cores < 1 ? 1 : cores).clamp(1, 8);
    return switch (speed) {
      'light' => (n / 4).ceil(),
      'medium' => (n / 2).ceil(),
      _ => 0,
    };
  }

  EnlargerSettings copyWith({
    int? quality,
    bool? half,
    String? demosaic,
    bool? dust,
    bool? border,
    bool? date,
    bool? keepRaw,
    String? thumbSize,
    String? language,
    String? speed,
    bool? contactSheet,
    bool? updates,
  }) =>
      EnlargerSettings(
        quality: quality ?? this.quality,
        half: half ?? this.half,
        demosaic: demosaic ?? this.demosaic,
        dust: dust ?? this.dust,
        border: border ?? this.border,
        date: date ?? this.date,
        keepRaw: keepRaw ?? this.keepRaw,
        thumbSize: thumbSize ?? this.thumbSize,
        language: language ?? this.language,
        speed: speed ?? this.speed,
        contactSheet: contactSheet ?? this.contactSheet,
        updates: updates ?? this.updates,
      );

  Map<String, dynamic> toJson() => {
        'quality': quality,
        'half': half,
        'demosaic': demosaic,
        'dust': dust,
        'border': border,
        'date': date,
        'keepRaw': keepRaw,
        'thumbSize': thumbSize,
        'language': language,
        'speed': speed,
        'contactSheet': contactSheet,
        'updates': updates,
      };

  /// Missing or bad values fall back to the defaults.
  factory EnlargerSettings.fromJson(Map<String, dynamic> j) {
    const d = EnlargerSettings();
    T pick<T>(String k, T def) => j[k] is T ? j[k] as T : def;
    final q = (j['quality'] is num) ? (j['quality'] as num).round().clamp(70, 100) : d.quality;
    final dm = pick<String>('demosaic', d.demosaic);
    final ts = pick<String>('thumbSize', d.thumbSize);
    final lang = pick<String>('language', d.language);
    final speed = pick<String>('speed', d.speed);
    return EnlargerSettings(
      quality: q,
      half: pick('half', d.half),
      demosaic: demosaics.contains(dm) ? dm : d.demosaic,
      dust: pick('dust', d.dust),
      border: pick('border', d.border),
      date: pick('date', d.date),
      keepRaw: pick('keepRaw', d.keepRaw),
      thumbSize: thumbSizes.containsKey(ts) ? ts : d.thumbSize,
      language: languages.contains(lang) ? lang : d.language,
      speed: speeds.contains(speed) ? speed : d.speed,
      contactSheet: pick('contactSheet', d.contactSheet),
      updates: pick('updates', d.updates),
    );
  }
}

/// Settings kept in a JSON file (the app's private folder).
class SettingsStore {
  final File file;
  SettingsStore(this.file);

  Future<EnlargerSettings> load() async {
    try {
      final j = jsonDecode(await file.readAsString());
      if (j is Map<String, dynamic>) {
        final s = EnlargerSettings.fromJson(j);
        // the old global exposure: written out again without it
        if (j.containsKey('ev')) await save(s);
        return s;
      }
    } catch (_) {
      // none yet, or unreadable: the defaults
    }
    return const EnlargerSettings();
  }

  Future<void> save(EnlargerSettings s) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(s.toJson()));
    await tmp.rename(file.path);
  }
}
