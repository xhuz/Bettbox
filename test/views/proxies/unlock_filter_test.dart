import 'package:bett_box/common/common.dart';
import 'package:bett_box/enum/enum.dart';
import 'package:bett_box/l10n/l10n.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/state.dart';
import 'package:bett_box/views/proxies/card.dart';
import 'package:bett_box/views/proxies/tab.dart';
import 'package:bett_box/views/proxies/list.dart';
import 'package:bett_box/views/proxies/unlock_filter.dart';
import 'package:bett_box/views/proxies/unlock_selection.dart';
import 'package:bett_box/widgets/group_tab_bar.dart';
import 'package:bett_box/widgets/text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final tab in [true, false]) {
    testWidgets(
      'single-platform selection narrows cards and All restores order tab=$tab',
      (tester) async {
        const nodes = [
          'Tokyo 01',
          'Tokyo 02',
          'Singapore 01',
          'London 03',
          'Seattle 02',
          'Osaka 01',
          'Taipei 02',
          'Paris 04',
        ];
        final group = Group(
          name: 'Manual',
          type: GroupType.Selector,
          now: nodes.first,
          all: [for (final name in nodes) Proxy(name: name, type: 'AnyTLS')],
        );
        globalState.appState = AppState(
          brightness: Brightness.light,
          version: 0,
          viewSize: const Size(440, 720),
          requests: FixedList(maxLength),
          logs: FixedList(maxLogLength),
          traffics: FixedList(30),
          totalTraffic: Traffic(),
          systemUiOverlayStyle: const SystemUiOverlayStyle(),
          groups: [group],
          runTime: 0,
        );
        globalState.config = Config(
          themeProps: defaultThemeProps,
          currentProfileId: 'p',
          profiles: const [
            Profile(
              id: 'p',
              label: 'p',
              unfoldSet: {'Manual'},
              currentGroupName: 'Manual',
              autoUpdateDuration: Duration(days: 1),
            ),
          ],
          appSetting: const AppSettingProps(
            showProxyUnlockTags: true,
            proxyUnlockPlatforms: [
              MediaPlatform.openai,
              MediaPlatform.netflix,
              MediaPlatform.youtube,
            ],
          ),
        );
        final store = MediaUnlockStore(
          invoke: (_) async => {
            for (final name in nodes.take(5))
              name: {
                'openai': {
                  'status': 'unlocked',
                  'checkedAt': DateTime.now().millisecondsSinceEpoch ~/ 1000,
                },
              },
          },
        );
        await store.load('p');
        final old = mediaUnlockStore.results.value;
        mediaUnlockStore.results.value = store.results.value;
        addTearDown(() {
          mediaUnlockStore.results.value = old;
          store.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unlockStoreProvider.overrideWithValue(store),
              unlockPreferencesProvider.overrideWith((_) async => null),
            ],
            child: MaterialApp(
              localizationsDelegates: const [AppLocalizations.delegate],
              home: Scaffold(
                appBar: AppBar(actions: [UnlockFilterButton(tab: tab)]),
                body: Center(
                  child: SizedBox(
                    width: 440,
                    child: Consumer(
                      builder: (context, ref, _) {
                        globalState.appController = AppController(context, ref);
                        globalState.measure = Measure.of(context, 1);
                        return tab
                            ? const ProxiesTabView()
                            : const ProxiesListView();
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProxyCard), findsNWidgets(8));
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ChatGPT'));
        await tester.pumpAndSettle();
        expect(find.byType(ProxyCard), findsNWidgets(5));
        expect(find.text(appLocalizations.unlockFilterMore), findsOneWidget);
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text(appLocalizations.categoryAll));
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<ProxyCard>(find.byType(ProxyCard))
              .map((c) => c.proxy.name),
          nodes,
        );
        if (tab) {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(ProxiesTabView)),
          );
          container.read(groupsProvider.notifier).value = [
            group,
            const Group(
              name: 'Google',
              type: GroupType.Selector,
              all: [Proxy(name: 'Manual', type: 'Selector')],
            ),
          ];
          await tester.pumpAndSettle();
          final controller = tester
              .widget<GroupTabBar>(find.byType(GroupTabBar))
              .controller;
          controller.animateTo(1);
          await tester.pumpAndSettle();
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text('ChatGPT'));
          await tester.pumpAndSettle();
          expect(find.text('5/8'), findsOneWidget);
          await tester.longPress(find.byType(ProxyCard));
          await tester.pumpAndSettle();
          final labels = tester
              .widgetList<EmojiText>(find.byType(EmojiText))
              .map((w) => w.text);
          expect(labels, contains(nodes[4]));
          expect(labels, isNot(contains(nodes[6])));
          Navigator.of(tester.element(find.byType(ProxiesTabView))).pop();
          await tester.pumpAndSettle();
          controller.animateTo(0);
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(8));
          controller.animateTo(1);
          await tester.pumpAndSettle();
          expect(find.text('5/8'), findsOneWidget);
        } else {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(ProxiesListView)),
          );
          container.read(groupsProvider.notifier).value = [
            group,
            group.copyWith(name: 'Japan', all: group.all.take(2).toList()),
          ];
          globalState.appController.updateCurrentUnfoldSet({'Manual', 'Japan'});
          await tester.pumpAndSettle();
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text('ChatGPT'));
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(2));
          await tester.tap(find.byType(DropdownButton<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Manual').last);
          await tester.pumpAndSettle();
          expect(
            tester
                .widgetList<ProxyCard>(find.byType(ProxyCard))
                .where((card) => card.groupName == 'Manual')
                .map((card) => card.proxy.name),
            nodes,
          );
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text('ChatGPT'));
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(5));
        }
      },
    );
  }
}
