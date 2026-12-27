// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The colour filter and the paper chosen for a roll: one choice for all of it, or frame by frame. Each frame keeps only
// what it has of its own, the rest follows the roll (as the exposure does); going back to one choice for the whole roll
// loses nothing. The film is always the whole roll's (Selection.film). The same as in the desktop window. Kept in
// looks.json in the app's files.
import 'dart:convert';
import 'dart:io';

/// One choice for the whole roll, or each frame its own.
enum LookMode { roll, frame }

/// What is chosen: the filter before the film, or the paper after it.
enum LookPart { filter, paper }

/// A filter (a key of filters.json) and a paper (a key of papers.json).
class Look {
  final String filter, paper;
  const Look({this.filter = noFilter, this.paper = usualPaper});

  static const noFilter = 'none', usualPaper = '';

  String operator [](LookPart part) => part == LookPart.filter ? filter : paper;

  Look having(LookPart part, String value) =>
      part == LookPart.filter ? Look(filter: value, paper: paper) : Look(filter: filter, paper: value);

  @override
  bool operator ==(Object other) => other is Look && other.filter == filter && other.paper == paper;
  @override
  int get hashCode => Object.hash(filter, paper);
  @override
  String toString() => 'Look($filter, $paper)';
}

/// The choice for one roll.
class RollLook {
  LookMode _mode = LookMode.roll;
  Look _roll = const Look();
  Map<String, Map<LookPart, String>> _own = {};
  (Look, Map<String, Map<LookPart, String>>, Set<String>)? _before;

  LookMode get mode => _mode;

  /// One choice for the roll, or frame by frame; what the frames have of their own stays for the next time.
  set mode(LookMode m) {
    _mode = m;
    _before = null;
  }

  /// The roll's own choice.
  Look get roll => _roll;

  /// What frame [name] has of its own (null: it follows the roll), while the choice is frame by frame.
  String? ownOf(String name, LookPart part) => _mode != LookMode.frame ? null : _own[name]?[part];

  /// The frames that have something of their own, used now or not.
  Iterable<String> get frames => _own.keys;

  /// How many frames have a choice of their own that is not used now.
  int get kept => _mode == LookMode.roll ? _own.length : 0;

  /// Chooses [value] for the whole roll, or, frame by frame, for [names]. What is the same as the roll's is not kept.
  void set(LookPart part, String value, Iterable<String> names) {
    _before = null;
    if (_mode == LookMode.roll) {
      _roll = _roll.having(part, value);
      return;
    }
    for (final n in names) {
      final own = _own.putIfAbsent(n, () => {});
      if (value == _roll[part]) {
        own.remove(part);
      } else {
        own[part] = value;
      }
      if (own.isEmpty) _own.remove(n);
    }
  }

  /// The choice of frame [name] for the whole roll; [undo] takes it back until something else is chosen, and returns
  /// [ticks], the frames that were to be developed.
  void applyToRoll(String name, {Set<String> ticks = const {}}) {
    final own = _own[name] ?? const {};
    _before = (_roll, _own, {...ticks});
    _roll = Look(filter: own[LookPart.filter] ?? _roll.filter, paper: own[LookPart.paper] ?? _roll.paper);
    _own = {};
  }

  /// [applyToRoll] can be taken back.
  bool get canUndo => _before != null;

  Set<String>? undo() {
    final before = _before;
    if (before == null) return null;
    _before = null;
    final (roll, own, ticks) = before;
    _roll = roll;
    _own = own;
    return ticks;
  }

  /// Nothing was ever chosen.
  bool get plain => _mode == LookMode.roll && _roll == const Look() && _own.isEmpty;

  /// The same choice, on its own (for a run under way).
  RollLook copy() => RollLook()
    .._mode = _mode
    .._roll = _roll
    .._own = {for (final e in _own.entries) e.key: {...e.value}};

  Map<String, dynamic> toJson() => {
        'mode': _mode.name,
        'roll': {'filter': _roll.filter, 'paper': _roll.paper},
        if (_own.isNotEmpty) 'own': {for (final e in _own.entries) e.key: {for (final p in e.value.entries) p.key.name: p.value}},
      };

  /// What cannot be read is as if it was never chosen.
  static RollLook fromJson(Object? j) {
    final look = RollLook();
    if (j is! Map) return look;
    if (j['mode'] == LookMode.frame.name) look._mode = LookMode.frame;
    String? text(Object? m, LookPart part) => m is Map && m[part.name] is String ? m[part.name] as String : null;
    final roll = j['roll'], own = j['own'];
    look._roll = Look(filter: text(roll, LookPart.filter) ?? Look.noFilter, paper: text(roll, LookPart.paper) ?? Look.usualPaper);
    if (own is Map) {
      for (final MapEntry(:key, :value) in own.entries) {
        final parts = {for (final p in LookPart.values) p: ?text(value, p)};
        if (parts.isNotEmpty) look._own['$key'] = parts;
      }
    }
    return look;
  }
}

/// The choices kept in a JSON file, by the roll ([Roll.lookKey]), the one changed last at the end.
class LookStore {
  final File file;
  LookStore(this.file);

  /// The last ones changed are kept.
  static const most = 200;

  Future<Map<String, RollLook>> load() async {
    try {
      final j = jsonDecode(await file.readAsString());
      if (j is Map) return {for (final e in j.entries) '${e.key}': RollLook.fromJson(e.value)};
    } catch (_) {
      // none yet, or unreadable
    }
    return {};
  }

  Future<void> _last = Future.value();

  /// One after another: the choices come faster than the file is written.
  Future<void> save(Map<String, RollLook> all) {
    final kept = [for (final e in all.entries) if (!e.value.plain) e];
    final text = const JsonEncoder.withIndent('  ')
        .convert({for (final e in kept.skip(kept.length > most ? kept.length - most : 0)) e.key: e.value.toJson()});
    return _last = _last.catchError((_) {}).then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(text);
      await tmp.rename(file.path);
    });
  }
}
