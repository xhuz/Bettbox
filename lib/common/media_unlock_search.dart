import 'dart:collection';

import 'package:bett_box/clash/clash.dart';
import 'package:bett_box/models/media_unlock.dart';
import 'package:flutter/foundation.dart';

import 'media_unlock_checker.dart';
import 'media_unlock_store.dart';

/// One search belongs to a single profile, platform and set of candidate nodes.
class MediaUnlockSearch extends ChangeNotifier {
  MediaUnlockSearch({
    required this.profile,
    required this.platform,
    required Map<String, int?> delays,
    required this.store,
    Future<int> Function()? open,
    Future<void> Function()? close,
    MediaUnlockChecker Function(String, int)? checker,
  }) : candidates = delays.keys.toSet(),
       open = open ?? (() => clashCore.startToolProxy()),
       close = close ?? (() => clashCore.stopToolProxy()),
       checker =
           checker ??
           ((name, port) => MediaUnlockChecker(
             proxy: clashCore.toolProxyRoute(name, port),
           )) {
    final order = delays.keys.toList();
    final index = {for (final (i, name) in order.indexed) name: i};
    int rank(String name) => switch (delays[name]) {
      final int ms when ms > 0 => ms,
      final int ms when ms < 0 => 1 << 31,
      _ => 1 << 30,
    };
    order.sort((a, b) {
      final diff = rank(a).compareTo(rank(b));
      return diff != 0 ? diff : index[a]!.compareTo(index[b]!);
    });
    _queue.addAll(order);
    _readCache();
    store.results.addListener(_readCache);
    store.activeBatches.addListener(_manualChanged);
  }

  final String profile;
  final MediaPlatform platform;
  final MediaUnlockStore store;
  static bool isFresh(MediaUnlockResult result, DateTime now) {
    final checkedAt = result.checkedAt;
    if (checkedAt == null || checkedAt.isAfter(now)) return false;
    final ttl = switch (result.status) {
      MediaUnlockStatus.unlocked => const Duration(hours: 24),
      MediaUnlockStatus.failed => const Duration(minutes: 30),
      MediaUnlockStatus.testing || MediaUnlockStatus.unknown => Duration.zero,
      _ => const Duration(hours: 12),
    };
    return now.difference(checkedAt) < ttl;
  }

  final Future<int> Function() open;
  final Future<void> Function() close;
  final MediaUnlockChecker Function(String, int) checker;
  final Set<String> candidates;
  final _queue = Queue<String>();
  final _done = <String>{};
  final _hits = <String>{};
  final matchingNodes = ValueNotifier<Set<String>>(const {});
  Set<String> get hits => matchingNodes.value;
  final _active = <MediaUnlockChecker, String>{};
  int _generation = 0;
  int _goal = 5;
  bool running = false;
  bool unavailable = false;
  int get completed => _done.length;
  bool get finished => completed == candidates.length;

  void _manualChanged() {
    if (store.activeBatches.value > 0) stop();
  }

  void _readCache() {
    if (profile != store.profile) {
      stop();
      return;
    }
    final now = DateTime.now();
    final previous = completed;
    var changed = false;
    for (final name in candidates) {
      final result = store.results.value[name]?[platform];
      if (result == null || !isFresh(result, now)) continue;
      _done.add(name);
      final hit = result.status == MediaUnlockStatus.unlocked;
      if (hit ? _hits.add(name) : _hits.remove(name)) changed = true;
    }
    if (changed) matchingNodes.value = Set.unmodifiable(_hits);
    if (changed || previous != completed) notifyListeners();
  }

  void stop() {
    _generation++;
    if (!running) return;
    for (final task in _active.keys) {
      _queue.addFirst(_active[task]!);
      task.cancel();
    }
    _active.clear();
    running = false;
    notifyListeners();
  }

  Future<void> start({bool more = false}) async {
    final requested = _generation;
    await store.ready;
    if (requested != _generation ||
        running ||
        finished ||
        profile != store.profile ||
        store.activeBatches.value > 0) {
      return;
    }
    if (more && hits.length >= _goal) _goal = hits.length + 5;
    if (hits.length >= _goal) return;
    final generation = ++_generation;
    running = true;
    unavailable = false;
    notifyListeners();
    try {
      final port = await open();
      if (generation != _generation) return;
      if (port <= 0) {
        unavailable = true;
        return;
      }
      Future<void> worker() async {
        while (generation == _generation &&
            hits.length + _active.length < _goal) {
          while (_queue.isNotEmpty && _done.contains(_queue.first)) {
            _queue.removeFirst();
          }
          if (_queue.isEmpty) return;
          final name = _queue.removeFirst();
          final task = checker(name, port);
          _active[task] = name;
          MediaUnlockResult result;
          try {
            result = await task.checkPlatform(platform);
          } catch (_) {
            result = MediaUnlockResult(
              platform: platform,
              status: MediaUnlockStatus.failed,
            );
          } finally {
            _active.remove(task);
          }
          if (generation != _generation) return;
          if (!_done.contains(name)) store.update(profile, name, result);
        }
      }

      await Future.wait(List.generate(3, (_) => worker()));
    } catch (_) {
      if (generation == _generation) unavailable = true;
    } finally {
      if (generation == _generation) {
        running = false;
        notifyListeners();
      }
      try {
        await close();
      } catch (_) {
        debugPrint('Could not release unlock search proxy');
      }
    }
  }

  @override
  void dispose() {
    store.results.removeListener(_readCache);
    store.activeBatches.removeListener(_manualChanged);
    matchingNodes.dispose();
    _generation++;
    for (final task in _active.keys) {
      task.cancel();
    }
    super.dispose();
  }
}
