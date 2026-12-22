import 'dart:async';

import 'package:bett_box/common/common.dart';
import 'package:bett_box/common/media_unlock_search.dart';
import 'package:bett_box/models/media_unlock.dart';
import 'package:flutter_test/flutter_test.dart';

class _Checker extends MediaUnlockChecker {
  final pending = Completer<MediaUnlockResult>();

  @override
  Future<MediaUnlockResult> checkPlatform(MediaPlatform platform) =>
      pending.future;

  void finish([MediaUnlockStatus status = MediaUnlockStatus.unlocked]) {
    pending.complete(
      MediaUnlockResult(platform: MediaPlatform.openai, status: status),
    );
  }
}

void main() {
  late MediaUnlockStore store;
  late MediaUnlockSearch search;
  final requests = <(String, _Checker)>[];
  int leases = 0;
  setUp(() async {
    requests.clear();
    store = MediaUnlockStore(invoke: (_) async => {});
    await store.load('p');
    search = MediaUnlockSearch(
      store: store,
      profile: 'p',
      platform: MediaPlatform.openai,
      delays: {
        'timeout': -1,
        'unknown': null,
        for (var i = 8; i > 0; i--) 'n$i': i,
      },
      open: () async {
        leases++;
        return 123;
      },
      close: () async {
        leases--;
      },
      checker: (name, port) {
        final c = _Checker();
        requests.add((name, c));
        return c;
      },
    );
  });
  tearDown(() async {
    search.dispose();
    await store.flush();
    store.dispose();
    expect(leases, 0);
  });

  Future<void> tick() => Future<void>.delayed(Duration.zero);

  test('freshness depends on status and excludes unknown timestamps', () {
    final now = DateTime(2026, 12, 22);
    for (final (status, ttl) in [
      (MediaUnlockStatus.unlocked, const Duration(hours: 24)),
      (MediaUnlockStatus.limited, const Duration(hours: 12)),
      (MediaUnlockStatus.blocked, const Duration(hours: 12)),
      (MediaUnlockStatus.failed, const Duration(minutes: 30)),
    ]) {
      final result = MediaUnlockResult(
        platform: MediaPlatform.openai,
        status: status,
      );
      expect(MediaUnlockSearch.isFresh(result, now), isFalse);
      final boundary = now.subtract(ttl);
      expect(
        MediaUnlockSearch.isFresh(result.copyWith(checkedAt: boundary), now),
        isFalse,
      );
      expect(
        MediaUnlockSearch.isFresh(
          result.copyWith(checkedAt: boundary.add(const Duration(seconds: 1))),
          now,
        ),
        isTrue,
      );
    }
  });

  test(
    'partial results are skipped and a manual batch preempts discovery',
    () async {
      store.update(
        'p',
        'n1',
        const MediaUnlockResult(
          platform: MediaPlatform.openai,
          status: MediaUnlockStatus.limited,
        ),
      );
      final run = search.start();
      await tick();
      expect(requests.map((r) => r.$1), ['n2', 'n3', 'n4']);
      expect(search.hits, isEmpty);
      store.activeBatches.value++;
      expect(search.running, isFalse);
      for (final task in requests) {
        task.$2.finish();
      }
      await run;
      await search.start();
      expect(requests, hasLength(3));
      expect(search.hits, isEmpty);
      store.activeBatches.value--;
    },
  );

  test(
    'lowest delays first, three workers, stop at five and continue',
    () async {
      final run = search.start();
      await tick();
      expect(requests.map((r) => r.$1), ['n1', 'n2', 'n3']);
      for (final task in requests.toList()) {
        task.$2.finish();
      }
      await tick();
      expect(requests.length, 5);
      requests[3].$2.finish();
      requests[4].$2.finish();
      await run;
      expect(search.hits.length, 5);
      expect(search.finished, isFalse);
      final rest = search.start(more: true);
      for (var i = 5; i < 10; i++) {
        await tick();
        requests[i].$2.finish(MediaUnlockStatus.blocked);
      }
      await rest;
      expect(requests.last.$1, 'timeout');
      expect(search.finished, isTrue);
      expect(search.hits.length, 5);
    },
  );

  test('cached hits avoid starting a tool proxy', () async {
    for (var i = 1; i <= 5; i++) {
      store.update(
        'p',
        'n$i',
        const MediaUnlockResult(
          platform: MediaPlatform.openai,
          status: MediaUnlockStatus.unlocked,
        ),
      );
    }
    await search.start();
    expect(requests, isEmpty);
    expect(search.hits.length, 5);
  });

  test('stop discards late responses and puts interrupted work back', () async {
    final run = search.start();
    await tick();
    search.stop();
    for (final task in requests) {
      task.$2.finish();
    }
    await run;
    expect(store.results.value, isEmpty);
    final next = search.start(more: true);
    await tick();
    expect(requests.skip(3).map((r) => r.$1).toSet(), {'n1', 'n2', 'n3'});
    await store.load('other');
    for (final task in requests.skip(3)) {
      task.$2.finish();
    }
    await next;
    expect(store.results.value, isEmpty);
  });
}
