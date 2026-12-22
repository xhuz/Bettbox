import 'package:bett_box/common/common.dart';
import 'package:bett_box/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Entries = Map<String, Map<String, Map<String, Object>>>;

void main() {
  late MediaUnlockStore store;
  late Map<String, _Entries> database;
  late int writes;
  late bool unavailable;

  setUp(() {
    database = {};
    writes = 0;
    unavailable = false;
    store = MediaUnlockStore(
      invoke: (request) async {
        if (unavailable) throw StateError('offline');
        final id = request['profile'] as String;
        if (request['op'] == 'delete') {
          database.remove(id);
          return {};
        }
        if (request['op'] == 'write') writes++;
        final data = database.putIfAbsent(id, () => {});
        final entries =
            request['entries'] as _Entries? ??
            const <String, Map<String, Map<String, Object>>>{};
        for (final node in entries.entries) {
          (data[node.key] ??= {}).addAll(node.value);
        }
        return data;
      },
    );
  });

  tearDown(() => store.dispose());

  test('new profile starts empty without writing any records', () async {
    await store.load('a');
    expect(store.results.value, isEmpty);
    expect(writes, 0);
  });

  test('persists detailed results and updates a node independently', () async {
    await store.load('a');
    store.update(
      'a',
      'node',
      const MediaUnlockResult(
        platform: MediaPlatform.claude,
        status: MediaUnlockStatus.unlocked,
      ),
    );
    store.update(
      'a',
      'other',
      const MediaUnlockResult(
        platform: MediaPlatform.youtube,
        status: MediaUnlockStatus.unlocked,
      ),
    );
    store.update(
      'a',
      'node',
      const MediaUnlockResult(
        platform: MediaPlatform.claude,
        status: MediaUnlockStatus.blocked,
        region: 'SG',
        latency: 65,
        ip: '192.0.2.1',
        colo: 'SIN',
        isWarp: true,
      ),
    );
    await store.flush();
    expect(writes, 1);
    expect(database['a']?['node']?['claude']?['checkedAt'], isPositive);
    await store.load('b');

    await store.load('a');

    final result = store.results.value['node']?[MediaPlatform.claude];
    expect(result?.status, MediaUnlockStatus.blocked);
    expect(result?.region, 'SG');
    expect(result?.latency, 65);
    expect(
      result?.checkedAt?.millisecondsSinceEpoch,
      (database['a']?['node']?['claude']?['checkedAt'] as int) * 1000,
    );
    expect(result?.ip, '192.0.2.1');
    expect(result?.colo, 'SIN');
    expect(result?.isWarp, isTrue);
    expect(
      store.results.value['other']?[MediaPlatform.youtube]?.status,
      MediaUnlockStatus.unlocked,
    );
  });

  const result = MediaUnlockResult(
    platform: MediaPlatform.youtube,
    status: MediaUnlockStatus.unlocked,
  );

  test(
    'switch isolates late checks and deletion clears the selected profile',
    () async {
      await store.load('a');
      store.update('a', 'node', result);
      await store.load('b');
      store.update('a', 'node', result);
      expect(store.results.value, isEmpty);
      store.update('b', 'node', result.copyWith(region: 'US'));
      await store.flush();
      await store.deleteProfile('b');
      expect(store.results.value, isEmpty);
      expect(database.containsKey('b'), isFalse);
      await store.load('a');
      expect(
        store.results.value['node']?[MediaPlatform.youtube]?.region,
        isNull,
      );
      expect(
        store.results.value['node']?[MediaPlatform.youtube]?.status,
        MediaUnlockStatus.unlocked,
      );
    },
  );

  test('retry keeps the latest check after a failed write', () async {
    await store.load('a');
    unavailable = true;
    store.update('a', 'node', result);
    await store.flush();
    unavailable = false;
    store.update('a', 'node', result.copyWith(region: 'SG'));
    await store.flush();
    expect(database['a']?['node']?['youtube']?['region'], 'SG');
  });

  test('a deferred deletion cannot be undone by a pending write', () async {
    await store.load('a');
    store.update('a', 'node', result);
    await store.flush();
    store.update('a', 'node', result.copyWith(region: 'JP'));
    unavailable = true;
    await store.deleteProfile('a');
    unavailable = false;
    await store.flush();
    expect(database.containsKey('a'), isFalse);
  });
}
