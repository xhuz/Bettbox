import 'dart:async';

import 'package:bett_box/clash/clash.dart';
import 'package:bett_box/models/media_unlock.dart';
import 'package:flutter/foundation.dart';

typedef MediaUnlockResults = Map<String, Map<MediaPlatform, MediaUnlockResult>>;

typedef _UnlockEntries = Map<String, Map<String, Map<String, Object>>>;

class MediaUnlockStore {
  static final _platforms = MediaPlatform.values.asNameMap();
  static final _statuses = MediaUnlockStatus.values.asNameMap();

  final results = ValueNotifier<MediaUnlockResults>(const {});
  MediaUnlockStore({
    Future<Map<String, dynamic>> Function(Map<String, Object>)? invoke,
  }) : _invoke = invoke ?? ((request) => clashCore.unlockStore(request));

  final Future<Map<String, dynamic>> Function(Map<String, Object>) _invoke;
  Future<void> _queue = Future.value();
  String? _profile;
  String? get profile => _profile;
  bool _loaded = false;
  Future<void> get ready => _loaded ? Future.value() : _queue;

  // Foreground batch tools take priority over automatic discovery.
  final activeBatches = ValueNotifier<int>(0);

  Timer? _timer;
  final _pending = <String, _UnlockEntries>{};
  final _deletions = <String>{};

  void dispose() {
    _timer?.cancel();
    activeBatches.dispose();
    results.dispose();
  }

  Future<void> _enqueue(Future<void> Function() task) {
    return _queue = _queue.then((_) => task()).catchError((Object error) {
      debugPrint('Unlock database operation failed: ${error.runtimeType}');
    });
  }

  Future<void> load(String? id) {
    if (_profile == id && _loaded) return flush();
    final changed = _profile != id;
    _profile = id;
    _loaded = false;
    if (changed) results.value = const {};
    flush();
    if (id == null) return _queue;
    return _enqueue(() async {
      final data = await _invoke({'op': 'load', 'profile': id});
      if (_profile == id) {
        final loaded = _decodeEntries(data);
        // A check may have completed while the database was being read.
        for (final node in results.value.entries) {
          loaded[node.key] = Map.unmodifiable({
            ...?loaded[node.key],
            ...node.value,
          });
        }
        results.value = Map.unmodifiable(loaded);
        _loaded = true;
      }
    });
  }

  static MediaUnlockResults _decodeEntries(Map<String, dynamic> decoded) {
    final next = <String, Map<MediaPlatform, MediaUnlockResult>>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (value is! Map<String, dynamic>) continue;
      final platforms = <MediaPlatform, MediaUnlockResult>{};
      for (final entry in value.entries) {
        final platform = _platforms[entry.key];
        if (platform == null) continue;
        final result = _decodeResult(platform, entry.value);
        if (result != null) platforms[platform] = result;
      }
      if (platforms.isNotEmpty) {
        next[entry.key] = Map.unmodifiable(platforms);
      }
    }

    return next;
  }

  void update(String? id, String proxyName, MediaUnlockResult result) {
    if (id == null || id != _profile || proxyName.isEmpty) return;
    final previous = results.value[proxyName];
    final encoded = _encodeResult(result);
    final now = DateTime.now();
    results.value = Map.unmodifiable({
      ...results.value,
      proxyName: Map<MediaPlatform, MediaUnlockResult>.unmodifiable({
        ...?previous,
        result.platform: result.copyWith(checkedAt: now),
      }),
    });
    final nodes = _pending.putIfAbsent(id, () => {});
    final platforms = nodes.putIfAbsent(proxyName, () => {});
    platforms[result.platform.name] = {
      ...encoded,
      'checkedAt': now.millisecondsSinceEpoch ~/ 1000,
    };
    _timer ??= Timer(const Duration(milliseconds: 100), flush);
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (_pending.isEmpty && _deletions.isEmpty) return _queue;
    return _enqueue(() async {
      for (final id in _deletions.toList()) {
        _pending.remove(id);
        try {
          await _invoke({'op': 'delete', 'profile': id});
          _deletions.remove(id);
        } catch (_) {
          debugPrint('Unlock database deletion deferred');
        }
      }
      for (final id in _pending.keys.toList()) {
        final entries = _pending.remove(id);
        if (entries == null) continue;
        try {
          await _invoke({'op': 'write', 'profile': id, 'entries': entries});
        } catch (_) {
          // Retry on the next flush, preserving newer checks for the same key.
          final pending = _pending.putIfAbsent(id, () => {});
          for (final node in entries.entries) {
            pending[node.key] = {...node.value, ...?pending[node.key]};
          }
          debugPrint('Unlock database write deferred');
        }
      }
    });
  }

  Future<void> deleteProfile(String id) {
    if (_profile == id) {
      _profile = null;
      _loaded = false;
      results.value = const {};
    }
    _deletions.add(id);
    return flush();
  }

  static MediaUnlockResult? _decodeResult(
    MediaPlatform platform,
    Object? value,
  ) {
    if (value is! Map<String, dynamic>) return null;
    final status = _statuses[value['status']];
    if (status == null) return null;
    return MediaUnlockResult(
      platform: platform,
      status: status,
      region: switch (value['region']) {
        String value => value,
        _ => null,
      },
      latency: switch (value['latency']) {
        int value => value,
        _ => null,
      },
      colo: switch (value['colo']) {
        String value => value,
        _ => null,
      },
      ip: switch (value['ip']) {
        String value => value,
        _ => null,
      },
      isWarp: value['isWarp'] == true,
      checkedAt: switch (value['checkedAt']) {
        final int seconds when seconds > 0 && seconds <= 8640000000000 =>
          DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        _ => null,
      },
    );
  }

  static Map<String, Object> _encodeResult(MediaUnlockResult result) => {
    'status': result.status.name,
    'region': ?result.region,
    'latency': ?result.latency,
    'colo': ?result.colo,
    'ip': ?result.ip,
    if (result.isWarp) 'isWarp': true,
  };
}

final mediaUnlockStore = MediaUnlockStore();
