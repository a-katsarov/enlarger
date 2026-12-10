// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Loads small pictures (thumbnails, exposure previews) a few at a time, the newest request first, so the
// prints on screen come before those scrolled past; keeps the results in a small LRU.
import 'dart:async';
import 'dart:collection';

class _Job<T> {
  final Future<T?> Function() make;
  final Completer<T?> done = Completer<T?>();
  int refs = 1;
  _Job(this.make);
}

class LifoLoader<T> {
  /// How many run at once.
  final int concurrency;

  /// How many results are kept.
  final int maxCached;

  LifoLoader({this.concurrency = 3, this.maxCached = 4000});

  final LinkedHashMap<String, T?> _cache = LinkedHashMap();
  final LinkedHashMap<String, _Job<T>> _waiting = LinkedHashMap();
  final Map<String, _Job<T>> _running = {};
  final Set<String> _failed = {};
  final Set<String> _first = {};

  /// Something is known for [key] (a result, or that it has none).
  bool has(String key) => _cache.containsKey(key) || _failed.contains(key);

  /// A result (not "none") is loaded for [key].
  bool cached(String key) => _cache[key] != null;

  /// The result for [key] if loaded (and marks it recently used).
  T? peek(String key) {
    if (!_cache.containsKey(key)) return null;
    final v = _cache.remove(key);
    _cache[key] = v;
    return v;
  }

  /// The result for [key], loaded with [make] if it is not known yet. Call [release] when it is no longer
  /// wanted (a widget scrolled away): a request not started yet is then dropped.
  ///
  /// [first]: served before every other waiting request (the focused frame's preview).
  Future<T?> request(String key, Future<T?> Function() make, {bool first = false}) {
    if (first) {
      _first.add(key);
    } else {
      _first.remove(key);
    }
    if (_cache.containsKey(key)) return Future.value(peek(key));
    if (_failed.contains(key)) return Future.value(null);
    final running = _running[key];
    if (running != null) {
      running.refs++;
      return running.done.future;
    }
    final w = _waiting.remove(key);
    if (w != null) {
      w.refs++;
      _waiting[key] = w; // to the end: wanted again, so wanted first
      return w.done.future;
    }
    final j = _Job<T>(make);
    _waiting[key] = j;
    _pump();
    return j.done.future;
  }

  void release(String key) {
    final w = _waiting[key];
    if (w != null && --w.refs <= 0) {
      _waiting.remove(key);
      _first.remove(key);
      w.done.complete(null);
    }
    final r = _running[key];
    if (r != null && r.refs > 0) r.refs--;
  }

  void _pump() {
    while (_running.length < concurrency && _waiting.isNotEmpty) {
      final key = _waiting.keys.lastWhere(_first.contains, orElse: () => _waiting.keys.last);
      _first.remove(key);
      final j = _waiting.remove(key)!;
      _running[key] = j;
      Future<T?>.sync(j.make).then((v) {
        _put(key, v);
        j.done.complete(v);
      }, onError: (Object e) {
        _failed.add(key);
        j.done.complete(null);
      }).whenComplete(() {
        _running.remove(key);
        _pump();
      });
    }
  }

  void _put(String key, T? v) {
    _cache.remove(key);
    _cache[key] = v;
    while (_cache.length > maxCached) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Forgets results whose key matches (a print made again).
  void evict(bool Function(String key) test) {
    _cache.removeWhere((k, _) => test(k));
    _failed.removeWhere(test);
  }

  /// Tries again what failed (after the card is read again).
  void clearFailures() => _failed.clear();
}
