import 'dart:async';

import 'package:bett_box/common/media_unlock_search.dart';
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
import 'package:bett_box/widgets/keep_scope.dart';
import 'package:bett_box/widgets/text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Checker extends MediaUnlockChecker {
  final pending = Completer<MediaUnlockResult>();
  @override
  Future<MediaUnlockResult> checkPlatform(MediaPlatform platform) =>
      pending.future;
  @override
  void cancel() {
    if (!pending.isCompleted) finish(MediaUnlockStatus.failed);
  }

  void finish(MediaUnlockStatus status) {
    pending.complete(
      MediaUnlockResult(platform: MediaPlatform.openai, status: status),
    );
  }
}

void main() {
  for (final tab in [true, false]) {
    for (final live in [false, true]) {
      testWidgets('unlock filter selection and detection tab=$tab live=$live', (
        tester,
      ) async {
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
            for (final name in nodes.take(live ? 0 : 5))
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
        final active = ValueNotifier(true);
        addTearDown(active.dispose);
        final requests = <_Checker>[];
        var opens = 0;
        var closes = 0;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unlockStoreProvider.overrideWithValue(store),
              unlockSearchFactoryProvider.overrideWithValue(
                (profile, platform, delays, store) => MediaUnlockSearch(
                  profile: profile,
                  platform: platform,
                  delays: delays,
                  store: store,
                  open: () async => ++opens == 1 ? 0 : 123,
                  close: () async {
                    closes++;
                  },
                  checker: (_, _) {
                    final checker = _Checker();
                    requests.add(checker);
                    return checker;
                  },
                ),
              ),
              unlockPreferencesProvider.overrideWith((_) async => null),
            ],
            child: MaterialApp(
              theme: tab ? ThemeData.light() : ThemeData.dark(),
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
                        return ValueListenableBuilder(
                          valueListenable: active,
                          builder: (_, visible, child) => PageActivityScope(
                            isActive: visible,
                            child: child!,
                          ),
                          child: tab
                              ? const ProxiesTabView()
                              : const ProxiesListView(),
                        );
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
        if (live) {
          container.read(runTimeProvider.notifier).value = null;
          await tester.pump();
        }
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ChatGPT'));
        await tester.pumpAndSettle();
        if (live) {
          expect(find.text(l.unlockFilterOffline), findsOneWidget);
          expect(find.byType(ProxyCard), findsNothing);
          container.read(runTimeProvider.notifier).value = 0;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(find.text(l.testFailed), findsOneWidget);
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          await tester.tap(find.text(l.retry).last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          expect(requests, hasLength(3));
          requests.first.finish(MediaUnlockStatus.blocked);
          await tester.pump();
          await tester.pump();
          expect(find.text(l.mediaBatchSummary(1, 8, 0)), findsOneWidget);
          await tester.tapAt(const Offset(12, 500));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text(l.stop), findsNothing);
          expect(closes, 1);
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(opens, 2);
          expect(requests, hasLength(4));
          await tester.tap(find.text(l.stop));
          await tester.pumpAndSettle();
          expect(find.text(l.unlockFilterMore), findsOneWidget);
          expect(closes, 2);
          await tester.tap(find.text(l.unlockFilterMore));
          await tester.pump();
          await tester.pump();
          expect(find.text(l.stop), findsOneWidget);
          requests.last.finish(MediaUnlockStatus.unlocked);
          await tester.pump();
          await tester.pump();
          expect(find.text(l.mediaBatchSummary(2, 8, 1)), findsOneWidget);
          expect(tester.getTopLeft(find.byType(ProxyCard).first).dy, top);
          container.read(runTimeProvider.notifier).value = null;
          await tester.pumpAndSettle();
          expect(find.byType(ProxyCard), findsOneWidget);
          expect(find.text(l.unlockFilterOffline), findsOneWidget);
          expect(closes, opens);
          await tester.tapAt(const Offset(12, 500));
          await tester.pumpAndSettle();
          for (final node in nodes) {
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
          await tester.tap(find.byType(UnlockFilterButton));
          await tester.pumpAndSettle();
          expect(find.text(l.mediaBatchSummary(8, 8, 0)), findsOneWidget);
          expect(find.text(l.unlockFilterOffline), findsNothing);
          expect(find.text(l.unlockFilterMore), findsNothing);
          await tester.tapAt(const Offset(12, 500));
          await tester.pumpAndSettle();
          if (tab) {
            final second = group.copyWith(
              name: 'Japan',
              all: const [Proxy(name: 'Japan 01', type: 'AnyTLS')],
            );
            container.read(groupsProvider.notifier).value = [group, second];
            container
                .read(unlockSelectionsProvider.notifier)
                .select('Japan', MediaPlatform.openai);
            container.read(runTimeProvider.notifier).value = 0;
            await tester.pumpAndSettle();
            final controller = tester
                .widget<GroupTabBar>(find.byType(GroupTabBar))
                .controller;
            final previous = opens;
            controller.animateTo(1);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));
            controller.animateTo(0);
            await tester.pumpAndSettle();
            expect(opens, previous);
            controller.animateTo(1);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pump();
            expect(opens, previous + 1);
            final pending = requests.last;
            controller.animateTo(0);
            await tester.pumpAndSettle();
            expect(pending.pending.isCompleted, isTrue);
            expect(closes, opens);
            expect(store.results.value['Japan 01'], isNull);
            expect(find.text(l.unlockFilterEmpty), findsOneWidget);
          } else {
            active.value = false;
            container
                .read(unlockSelectionsProvider.notifier)
                .select('Manual', MediaPlatform.youtube);
            container.read(runTimeProvider.notifier).value = 0;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            final previous = opens;
            expect(closes, previous);
            active.value = true;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pump();
            expect(opens, previous + 1);
            active.value = false;
            await tester.pumpAndSettle();
            expect(closes, opens);
            expect(requests.last.pending.isCompleted, isTrue);
          }
          return;
        }
        expect(find.byType(ProxyCard), findsNWidgets(5));
        expect(tester.getTopLeft(find.byType(ProxyCard).first).dy, top);
        expect(find.text(l.unlockFilterMore), findsNothing);
        await tester.tap(find.byType(UnlockFilterButton));
        await tester.pumpAndSettle();
        expect(find.text(l.unlockFilterMore), findsOneWidget);
        await tester.tap(find.text(appLocalizations.categoryAll));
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
      });
    }
  }
}
