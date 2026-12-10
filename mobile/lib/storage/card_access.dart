// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Finding the card and knowing when it comes and goes (the desktop's green dot, gui/app.js poll).
// A "card" is any folder with DCIM the app may read: an SD card in a USB-OTG reader or in the phone's own
// slot, or a USB flash drive holding a copy of a card (DCIM/…, ML/SETTINGS/FILMOS.CFG). On Android the user
// picks the drive's root once; the permission is persisted and the drive is found again whenever it is put
// back in.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import 'android_storage.dart';
import 'directory_tree.dart';
import 'storage_tree.dart';

enum CardPresence {
  /// No card has been picked yet, and no drive is in.
  none,

  /// A picked card is in and readable (the green dot).
  present,

  /// A card was picked before, but it is not in now (the dot goes grey: “the card is not here”).
  absent,

  /// A drive is in, but the app has no permission for it yet (or what was picked has no DCIM): the user
  /// should pick its root.
  needsAccess,
}

class CardStatus {
  final CardPresence presence;

  /// The readable cards, when present (more than one: ask which, as “Which card?”).
  final List<StorageTree> cards;

  /// The drive waiting for a permission, to name it (the system's own words: “USB drive”, “SD card”).
  final String? pendingVolume;

  const CardStatus(this.presence, {this.cards = const [], this.pendingVolume});

  static const none = CardStatus(CardPresence.none);

  StorageTree? get card => cards.isEmpty ? null : cards.first;

  bool sameAs(CardStatus o) =>
      presence == o.presence && pendingVolume == o.pendingVolume && listEquals([for (final c in cards) c.id], [for (final c in o.cards) c.id]);
}

/// How the app finds cards. Android: SafCardAccess; tests and desktops: FolderCardAccess.
abstract class CardAccess {
  /// What is there now.
  Future<CardStatus> check();

  /// Lets the user pick a card (its root folder); the choice is remembered. Null if they backed out.
  /// Throws [StorageException] ('no_dcim') if the picked folder has no DCIM.
  Future<StorageTree?> pick();

  /// Forgets a picked card (and its permission).
  Future<void> forget(String id);

  /// Signals that something may have changed (a drive put in or taken out).
  Stream<void> get changes;
}

/// Cards as plain folders (tests; a desktop with mounted cards).
class FolderCardAccess implements CardAccess {
  final List<String> folders;
  final Future<String?> Function()? picker;
  final _changes = StreamController<void>.broadcast();

  FolderCardAccess(this.folders, {this.picker});

  /// Tell listeners to look again (tests).
  void poke() => _changes.add(null);

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<CardStatus> check() async {
    final present = <StorageTree>[];
    for (final f in folders) {
      if (await Directory('$f/DCIM').exists()) present.add(DirectoryTree(f));
    }
    if (present.isNotEmpty) return CardStatus(CardPresence.present, cards: present);
    return folders.isEmpty ? CardStatus.none : const CardStatus(CardPresence.absent);
  }

  @override
  Future<StorageTree?> pick() async {
    final p = await picker?.call();
    if (p == null) return null;
    if (!await Directory('$p/DCIM').exists()) throw const StorageException('no_dcim', 'no DCIM');
    if (!folders.contains(p)) folders.insert(0, p);
    return DirectoryTree(p);
  }

  @override
  Future<void> forget(String id) async => folders.remove(id);
}

/// Cards through the Storage Access Framework. The trees the app holds a permission for are tried in
/// turn (the last one opened first); any removable drive that is in without a readable tree asks for one.
class SafCardAccess implements CardAccess {
  final AndroidStorage storage;

  /// A small file remembering the trees in the order they were last used, with their names.
  final File memory;

  SafCardAccess(this.storage, this.memory);

  @override
  Stream<void> get changes => storage.events.map((_) {});

  Future<List<Map<String, String>>> _remembered() async {
    try {
      final l = jsonDecode(await memory.readAsString()) as List;
      return [for (final e in l) Map<String, String>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  Future<void> _remember(String uri, String name) async {
    final l = (await _remembered())..removeWhere((e) => e['uri'] == uri);
    l.insert(0, {'uri': uri, 'name': name});
    await memory.parent.create(recursive: true);
    await memory.writeAsString(jsonEncode(l));
  }

  /// Mark a card as the last used (it is tried first next time).
  Future<void> used(StorageTree t) async {
    if (t is SafTree) await _remember(t.uri, t.name);
  }

  @override
  Future<CardStatus> check() async {
    final held = await storage.persistedTrees();
    final names = {for (final e in await _remembered()) e['uri']!: e['name'] ?? ''};
    final order = [...names.keys.where(held.contains), ...held.where((u) => !names.containsKey(u))];
    final present = <StorageTree>[];
    var pickedWithoutDcim = false;
    for (final uri in order) {
      final info = await storage.treeInfo(uri);
      if (!info.available) continue;
      if (info.hasDcim) {
        present.add(SafTree(storage, uri, name: info.name.isNotEmpty ? info.name : (names[uri] ?? '')));
      } else {
        pickedWithoutDcim = true;
      }
    }
    if (present.isNotEmpty) return CardStatus(CardPresence.present, cards: present);
    final drives = (await storage.volumes()).where((v) => v.removable && v.mounted).toList();
    if (drives.isNotEmpty || pickedWithoutDcim) {
      return CardStatus(CardPresence.needsAccess, pendingVolume: drives.isNotEmpty ? drives.first.description : null);
    }
    return order.isEmpty ? CardStatus.none : const CardStatus(CardPresence.absent);
  }

  @override
  Future<StorageTree?> pick() async {
    final drives = (await storage.volumes()).where((v) => v.removable && v.mounted).toList();
    final t = await storage.pickTree(volumeUuid: drives.isNotEmpty ? drives.first.uuid : null);
    if (t == null) return null;
    final info = await storage.treeInfo(t.uri);
    if (!info.hasDcim) {
      await storage.releaseTree(t.uri);
      throw const StorageException('no_dcim', 'no DCIM in the picked folder');
    }
    await _remember(t.uri, info.name.isNotEmpty ? info.name : t.name);
    return SafTree(storage, t.uri, name: info.name.isNotEmpty ? info.name : t.name);
  }

  @override
  Future<void> forget(String id) async {
    await storage.releaseTree(id);
    final l = (await _remembered())..removeWhere((e) => e['uri'] == id);
    await memory.writeAsString(jsonEncode(l));
  }
}

/// Watches for the card: on drive events, when the app comes back to the front, and every [interval]
/// while it is in front (a drive's events do not reach every phone the same way).
class CardMonitor extends ChangeNotifier {
  final CardAccess access;
  final Duration interval;
  CardStatus _status = CardStatus.none;
  StreamSubscription<void>? _sub;
  AppLifecycleListener? _life;
  Timer? _timer;
  Future<CardStatus>? _inflight;
  bool _again = false, _disposed = false;

  CardMonitor(this.access, {this.interval = const Duration(seconds: 3)});

  CardStatus get status => _status;

  /// Starts watching. [lifecycle]: follow the app's foreground state (off in plain Dart tests).
  void start({bool lifecycle = true}) {
    _sub ??= access.changes.listen((_) => refresh());
    if (lifecycle && _life == null) {
      _life = AppLifecycleListener(onResume: () {
        refresh();
        _startTimer();
      }, onPause: () => _timer?.cancel());
    }
    _startTimer();
    refresh();
  }

  void _startTimer() {
    _timer?.cancel();
    if (interval > Duration.zero) _timer = Timer.periodic(interval, (_) => refresh());
  }

  /// Looks again now. A look already under way is followed by another, and both callers get the last.
  Future<CardStatus> refresh() {
    if (_inflight != null) {
      _again = true;
      return _inflight!;
    }
    return _inflight = _loop().whenComplete(() => _inflight = null);
  }

  Future<CardStatus> _loop() async {
    do {
      _again = false;
      CardStatus s;
      try {
        s = await access.check();
      } catch (_) {
        s = _status.presence == CardPresence.present ? const CardStatus(CardPresence.absent) : _status;
      }
      if (_disposed) return s;
      if (!s.sameAs(_status)) {
        _status = s;
        notifyListeners();
      }
    } while (_again);
    return _status;
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _life?.dispose();
    _timer?.cancel();
    super.dispose();
  }
}
