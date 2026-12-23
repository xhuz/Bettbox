import 'package:bett_box/enum/enum.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/views/proxies/unlock_groups.dart';
import 'package:bett_box/views/proxies/unlock_selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const hk1 = Proxy(name: 'HK1', type: 'AnyTLS');
  const hk2 = Proxy(name: 'HK2', type: 'AnyTLS');
  const jp = Proxy(name: 'JP', type: 'AnyTLS');
  const auto = Group(
    name: 'Auto',
    type: GroupType.URLTest,
    hidden: true,
    all: [hk1, hk2],
  );
  const hk = Group(
    name: 'HK',
    type: GroupType.Selector,
    now: 'HK2',
    all: [
      Proxy(name: 'Auto', type: 'URLTest'),
      hk2,
      hk1,
    ],
  );
  const japan = Group(name: 'Japan', type: GroupType.Selector, all: [jp]);
  for (final direct in [false, true]) {
    test('service and menu share matching leaves, include all = $direct', () {
      final service = Group(
        name: 'Google',
        type: GroupType.Selector,
        all: [
          const Proxy(name: 'Japan', type: 'Selector'),
          const Proxy(name: 'HK', type: 'Selector'),
          const Proxy(name: 'DIRECT', type: 'Direct'),
          if (direct) ...[hk2, hk1, jp],
        ],
      );
      final index = UnlockGroups(service, [service, hk, japan, auto]);
      expect(index.nodes, unorderedEquals(['HK1', 'HK2', 'JP']));
      expect(index.totals, {'Google': 3, 'HK': 2, 'Auto': 2, 'Japan': 1});
      final matches = index.match({'HK1'});
      expect(matches.counts, {'Google': 1, 'HK': 1, 'Auto': 1});
      expect(matches.filter(service).all.map((p) => p.name), [
        'HK',
        if (direct) 'HK1',
      ]);
      expect(matches.filter(hk).all.map((p) => p.name), ['Auto', 'HK1']);
      expect(matches.filter(hk).now, 'HK2');
      expect(hk.all, hasLength(3));
      expect(index.match({}).filter(service).all, isEmpty);
    });
  }

  test('cyclic and unresolved selectors never enter the probe queue', () {
    const a = Group(
      name: 'A',
      type: GroupType.Selector,
      all: [
        Proxy(name: 'B', type: 'Selector'),
        Proxy(name: 'Missing', type: 'Selector'),
        hk1,
      ],
    );
    const b = Group(
      name: 'B',
      type: GroupType.Selector,
      all: [
        Proxy(name: 'A', type: 'Selector'),
        hk2,
      ],
    );
    final index = UnlockGroups(a, [a, b]);
    expect(index.nodes, {'HK1', 'HK2'});
    expect(index.totals, {'A': 2, 'B': 2});
  });

  test(
    'per-group choices survive container recreation and isolate profiles',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      Future<ProviderContainer> load(String id) async {
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithValue(id),
            unlockPreferencesProvider.overrideWith((_) async => prefs),
          ],
        );
        addTearDown(container.dispose);
        await container.read(unlockPreferencesProvider.future);
        return container;
      }

      final first = await load('p');
      first.read(unlockSelectionsProvider.notifier)
        ..select('Google', MediaPlatform.openai)
        ..select('YouTube', MediaPlatform.youtube);
      expect((await load('other')).read(unlockSelectionsProvider), isEmpty);
      final second = await load('p');
      expect(second.read(unlockSelectionsProvider), {
        'Google': MediaPlatform.openai,
        'YouTube': MediaPlatform.youtube,
      });
      second.read(unlockSelectionsProvider.notifier).select('Google', null);
      expect((await load('p')).read(unlockSelectionsProvider), {
        'YouTube': MediaPlatform.youtube,
      });
    },
  );
}
