// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Other makes' cameras (the Darkrooms PRD: “Other brands”; desktop/sources.py unrolled, load_roll,
// unload_roll): RAW photos on a card that no roll's log names can be loaded by hand as a roll: a film and up
// to 36 photos, in the order they were shot. The roll is kept in the app's files (nothing on the card
// changes), gets the next free number and a folder NNN-YYYY-MM-DD like any other, stays after it is developed,
// and goes with “Take the roll away” (the photos and the prints stay). It is developed with the film's white
// balance (film_wb): an M-Film camera shoots at it already, another camera does not.
import 'dart:convert';
import 'dart:io';

/// The RAW files of the makes the core reads (desktop/cameras.py RAW_EXT).
const rawExtensions = {
  '.cr2', '.cr3', '.crw', '.nef', '.nrw', '.arw', '.srf', '.sr2', '.orf', '.ors', '.rw2', '.raf', '.dng', '.pef', //
  '.rwl', '.3fr', '.fff', '.iiq', '.erf', '.srw', '.x3f', '.kdc', '.mrw', '.raw',
};

/// At most a 36-frame film.
const maxManualFrames = 36;

bool isRawName(String name) {
  final i = name.lastIndexOf('.');
  return i > 0 && rawExtensions.contains(name.substring(i).toLowerCase());
}

class ManualFrame {
  /// The photo on the card (a path in its tree).
  final String path;

  /// When it was shot ("YYYY-MM-DD HH:MM:SS", the file's time).
  final String when;
  const ManualFrame(this.path, this.when);
}

class ManualRoll {
  final int number;
  final String film;

  /// "YYYY-MM-DD HH:MM:SS": when it was loaded (its folder's day).
  final String loaded;
  final List<ManualFrame> frames;
  const ManualRoll({required this.number, required this.film, required this.loaded, required this.frames});

  /// NNN-YYYY-MM-DD
  String get dirName => '${number.toString().padLeft(3, '0')}-${loaded.length >= 10 ? loaded.substring(0, 10) : loaded}';

  Map<String, dynamic> toJson() => {
        'number': number,
        'film': film,
        'loaded': loaded,
        'frames': [for (final f in frames) {'path': f.path, 'when': f.when}],
      };

  static ManualRoll? fromJson(Object? j) {
    if (j is! Map) return null;
    final n = j['number'], film = j['film'], loaded = j['loaded'], frames = j['frames'];
    if (n is! int || film is! String || loaded is! String || frames is! List) return null;
    return ManualRoll(number: n, film: film, loaded: loaded, frames: [
      for (final f in frames)
        if (f is Map && f['path'] is String) ManualFrame(f['path'] as String, '${f['when'] ?? ''}'),
    ]);
  }
}

/// The rolls loaded by hand, by the source (a card's or a camera's tree id) they came from.
class ManualRollStore {
  final File file;
  ManualRollStore(this.file);

  Future<Map<String, List<ManualRoll>>> load() async {
    try {
      final j = jsonDecode(await file.readAsString());
      if (j is Map) {
        return {
          for (final e in j.entries)
            if (e.value is List) '${e.key}': [for (final r in e.value as List) ?ManualRoll.fromJson(r)],
        };
      }
    } catch (_) {
      // none yet, or unreadable
    }
    return {};
  }

  Future<void> save(Map<String, List<ManualRoll>> all) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert({
      for (final e in all.entries)
        if (e.value.isNotEmpty) e.key: [for (final r in e.value) r.toJson()],
    }));
    await tmp.rename(file.path);
  }
}
