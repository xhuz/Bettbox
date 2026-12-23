import 'dart:async';
import 'dart:convert';

import 'package:bett_box/common/common.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final unlockPreferencesProvider = FutureProvider<SharedPreferences?>(
  (ref) => preferences.sharedPreferencesCompleter.future,
);

final unlockSelectionsProvider =
    NotifierProvider<UnlockSelections, Map<String, MediaPlatform>>(
      UnlockSelections.new,
    );

class UnlockSelections extends Notifier<Map<String, MediaPlatform>> {
  String _key = '';
  SharedPreferences? _prefs;

  @override
  Map<String, MediaPlatform> build() {
    final profile = ref.watch(currentProfileIdProvider);
    _prefs = ref.watch(unlockPreferencesProvider).value;
    if (profile == null) return {};
    _key = 'proxyUnlockFilters.$profile';
    final raw = _prefs?.getString(_key);
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return {};
      final platforms = MediaPlatform.values.asNameMap();
      return {
        for (final entry in data.entries) entry.key: ?platforms[entry.value],
      };
    } on FormatException {
      return {};
    }
  }

  void select(String group, MediaPlatform? platform) {
    final next = {...state}..remove(group);
    if (platform != null) next[group] = platform;
    state = next;
    unawaited(
      next.isEmpty
          ? _prefs?.remove(_key)
          : _prefs?.setString(
              _key,
              jsonEncode(next.map((k, v) => MapEntry(k, v.name))),
            ),
    );
  }
}

final unlockPlatformsProvider = Provider(
  (ref) => ref.watch(
    appSettingProvider.select(
      (s) => s.showProxyUnlockTags
          ? s.proxyUnlockPlatforms
          : const <MediaPlatform>[],
    ),
  ),
);

final activeUnlockFiltersProvider = Provider((ref) {
  final platforms = ref.watch(unlockPlatformsProvider);
  if (platforms.isEmpty) return const <String, MediaPlatform>{};
  return Map<String, MediaPlatform>.of(ref.watch(unlockSelectionsProvider))
    ..removeWhere((_, value) => !platforms.contains(value));
});
