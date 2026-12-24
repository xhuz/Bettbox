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
import 'package:bett_box/widgets/popup.dart';
import 'package:bett_box/widgets/text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Finder menuLabel(String label) => find.descendant(
  of: find.byType(CommonPopupMenu),
  matching: find.byWidgetPredicate((w) => w is EmojiText && w.text == label),
);

void main() {
  for (final tab in [true, false]) {
    for (final emptyCache in [false, true]) {
      testWidgets('cache filter tab=$tab empty=$emptyCache', (tester) async {
        if (emptyCache) {
          await tester.binding.setSurfaceSize(const Size(440, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));
        }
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
            for (final name in nodes.take(emptyCache ? 0 : 5))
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
              theme: tab ? ThemeData.light() : ThemeData.dark(),
              localizationsDelegates: const [AppLocalizations.delegate],
              home: Scaffold(
                appBar: AppBar(
                  actions: [
                    UnlockFilterButton(tab: tab),
                    if (!emptyCache) const SizedBox(width: 104),
                  ],
                ),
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
        final top = tester.getTopLeft(find.byType(ProxyCard).first).dy;
        final container = ProviderScope.containerOf(
          tester.element(find.byType(UnlockFilter)),
        );
        final l = appLocalizations;
        if (emptyCache) {
          container.read(runTimeProvider.notifier).value = null;
          await tester.pump();
        }
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        final menu = tester.getRect(find.byType(CommonPopupMenu));
        expect(
          menu.right,
          lessThanOrEqualTo(tester.getRect(find.byType(Scaffold)).right - 16),
        );
        expect(
          tester.widget<CommonPopupMenu>(find.byType(CommonPopupMenu)).items,
          hasLength(4),
        );
        final selected = container.read(selectedMapProvider);
        await tester.tap(menuLabel('ChatGPT'));
        await tester.pumpAndSettle();
        expect(find.byType(CommonPopupMenu), findsNothing);
        expect(container.read(selectedMapProvider), selected);
        expect(container.read(groupsProvider).first.all, hasLength(8));
        if (emptyCache) {
          expect(find.text(l.unlockFilterEmpty), findsOneWidget);
          expect(find.text(l.mediaUnlock), findsOneWidget);
          container.read(runTimeProvider.notifier).value = 0;
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(ProxyCard), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          final now = DateTime.now();
          store.results.value = {
            for (final (i, checked) in [
              now.subtract(const Duration(days: 30)),
              now.add(const Duration(hours: 1)),
              null,
            ].indexed)
              nodes[i]: {
                MediaPlatform.openai: MediaUnlockResult(
                  platform: MediaPlatform.openai,
                  status: MediaUnlockStatus.unlocked,
                  checkedAt: checked,
                ),
              },
          };
          await tester.pumpAndSettle();
          expect(
            tester
                .widgetList<ProxyCard>(find.byType(ProxyCard))
                .map((card) => card.proxy.name),
            unorderedEquals(nodes.take(3)),
          );
          for (final node in nodes.take(3)) {
            store.update(
              'p',
              node,
              const MediaUnlockResult(
                platform: MediaPlatform.openai,
                status: MediaUnlockStatus.blocked,
              ),
            );
          }
          await tester.pumpAndSettle();
          expect(find.text(l.unlockFilterEmpty), findsOneWidget);
          store.update(
            'p',
            nodes.last,
            const MediaUnlockResult(
              platform: MediaPlatform.openai,
              status: MediaUnlockStatus.unlocked,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<ProxyCard>(find.byType(ProxyCard)).proxy.name,
            nodes.last,
          );
          expect(tester.getTopLeft(find.byType(ProxyCard)).dy, top);
          expect(container.read(selectedMapProvider), selected);
          store.update(
            'p',
            nodes.last,
            const MediaUnlockResult(
              platform: MediaPlatform.openai,
              status: MediaUnlockStatus.blocked,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(l.unlockFilterEmpty), findsOneWidget);
          return;
        }
        expect(find.byType(ProxyCard), findsNWidgets(5));
        expect(tester.getTopLeft(find.byType(ProxyCard).first).dy, top);
        if (tab) {
          container.read(runTimeProvider.notifier).value = null;
          store.update(
            'p',
            nodes.last,
            const MediaUnlockResult(
              platform: MediaPlatform.openai,
              status: MediaUnlockStatus.unlocked,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(6));
          await store.load('other');
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNothing);
          await store.load('p');
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(5));
        }
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        final popup = tester.widget<CommonPopupMenu>(
          find.byType(CommonPopupMenu),
        );
        expect(popup.footer, isNull);
        expect(
          popup.items.where((item) => item.trailing != null).single.label,
          'ChatGPT',
        );
        await tester.tap(menuLabel(l.categoryAll));
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<ProxyCard>(find.byType(ProxyCard))
              .map((c) => c.proxy.name),
          nodes,
        );
        if (tab) {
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
          await tester.tap(menuLabel('ChatGPT'));
          await tester.pumpAndSettle();
          expect(find.text('5/8'), findsOneWidget);
          await tester.longPress(find.byType(ProxyCard));
          await tester.pumpAndSettle();
          final arrow = find.byWidgetPredicate(
            (widget) =>
                widget is AppIcon && widget.icon == Icons.chevron_right_rounded,
          );
          final divider = find
              .byWidgetPredicate(
                (widget) =>
                    widget is Divider &&
                    widget.indent == 8 &&
                    widget.endIndent == 8,
              )
              .first;
          expect(
            tester.getRect(divider).right - tester.getRect(arrow).right,
            closeTo(12, 1),
          );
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
          // The incoming group must be filtered before the tab index changes.
          final drag = await tester.startGesture(
            tester.getCenter(find.byType(TabBarView)),
          );
          await drag.moveBy(const Offset(-30, 0));
          await tester.pump();
          await drag.moveBy(const Offset(-160, 0));
          await tester.pump();
          expect(controller.index, 0);
          expect(find.text('5/8'), findsOneWidget);
          await drag.moveBy(const Offset(-180, 0));
          await drag.up();
          await tester.pumpAndSettle();
          expect(find.text('5/8'), findsOneWidget);
        } else {
          container.read(groupsProvider.notifier).value = [
            group,
            group.copyWith(name: 'Japan', all: group.all.take(2).toList()),
          ];
          globalState.appController.updateCurrentUnfoldSet({'Manual', 'Japan'});
          await tester.pumpAndSettle();
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          await tester.tap(menuLabel('ChatGPT'));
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
          await tester.tap(menuLabel('ChatGPT'));
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsNWidgets(5));
        }
      });
    }
  }
}
