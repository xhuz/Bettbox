import 'dart:async';

import 'package:bett_box/common/common.dart';
import 'package:bett_box/common/media_unlock_search.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/pages/media_unlock.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/state.dart';
import 'package:bett_box/widgets/keep_scope.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'unlock_groups.dart';
import 'unlock_selection.dart';

class _ListTarget extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(currentProfileIdProvider);
    ref.watch(unfoldSetProvider);
    return null;
  }

  void focus(String name) => state = name;
}

final _listTarget = NotifierProvider<_ListTarget, String?>(_ListTarget.new);

class UnlockFilterButton extends ConsumerWidget {
  const UnlockFilterButton({super.key, required this.tab});
  final bool tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platforms = ref.watch(unlockPlatformsProvider);
    final profile = ref.watch(currentProfileIdProvider);
    if (platforms.isEmpty ||
        profile == null ||
        ref.watch(unlockPreferencesProvider).isLoading) {
      return const SizedBox.shrink();
    }
    final Group? group;
    if (tab) {
      final state = ref.watch(proxiesTabStateProvider);
      group =
          state.groups.getGroup(state.currentGroupName ?? '') ??
          state.groups.firstOrNull;
    } else {
      final state = ref.watch(proxiesListStateProvider);
      final names = state.currentUnfoldSet.where(
        (n) => state.groups.getGroup(n) != null,
      );
      final target = ref.watch(_listTarget);
      group = state.groups.getGroup(
        (names.contains(target) ? target : names.lastOrNull) ?? '',
      );
    }
    if (group == null) return const SizedBox.shrink();
    final name = group.name;
    final current = ref.watch(activeUnlockFiltersProvider)[name];
    final session = current == null
        ? null
        : ref.watch(_sessionProvider((profile, group, current)));
    final icon = current == null
        ? const Icon(Icons.filter_list_rounded)
        : mediaPlatformIcon(context, current, size: 22);
    return MenuAnchor(
      key: ValueKey((profile, name)),
      consumeOutsideTap: true,
      builder: (context, controller, _) => IconButton(
        tooltip: '${appLocalizations.proxyUnlockTags} · $name',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: SizedBox.square(
          dimension: 28,
          child: Stack(
            alignment: Alignment.center,
            children: [
              icon,
              if (session != null)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: session.search,
                    builder: (context, _) => session.search.running
                        ? CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: context.colorScheme.primary,
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
        ),
      ),
      menuChildren: [
        for (final platform in <MediaPlatform?>[null, ...platforms])
          MenuItemButton(
            leadingIcon: platform == null
                ? const Icon(Icons.filter_list_rounded, size: 18)
                : mediaPlatformIcon(context, platform, size: 18),
            trailingIcon: current == platform
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: () {
              if (ref.read(currentProfileIdProvider) == profile) {
                ref
                    .read(unlockSelectionsProvider.notifier)
                    .select(name, platform);
              }
            },
            child: Text(platform?.defaultName ?? appLocalizations.categoryAll),
          ),
        if (session != null) ...[
          const Divider(height: 1),
          _DetectionStatus(session),
        ],
      ],
    );
  }
}

class UnlockScope extends InheritedWidget {
  const UnlockScope({
    super.key,
    required this.group,
    required this.matches,
    required super.child,
  });
  final String group;
  final UnlockMatches matches;

  static UnlockMatches? of(BuildContext context, String group) {
    final scope = context.dependOnInheritedWidgetOfExactType<UnlockScope>();
    return scope?.group == group ? scope?.matches : null;
  }

  @override
  bool updateShouldNotify(UnlockScope oldWidget) =>
      group != oldWidget.group || matches != oldWidget.matches;
}

class _DetectionStatus extends StatelessWidget {
  const _DetectionStatus(this.session, {this.empty = false});
  final _Session session;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final search = session.search;
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        final l = appLocalizations;
        final offline = !session.online && !search.finished;
        final failed = !offline && search.unavailable && !search.finished;
        final running = search.running;
        final total = search.candidates.length;
        final style = context.textTheme.bodySmall?.copyWith(
          color: context.colorScheme.onSurfaceVariant,
        );
        if (empty && running) {
          return const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              if (!empty)
                Text(
                  l.mediaBatchSummary(
                    search.completed,
                    total,
                    search.hits.length,
                  ),
                  style: style,
                ),
              if (offline)
                Text(l.unlockFilterOffline, style: style)
              else if (failed)
                Text(l.testFailed, style: style)
              else if (empty)
                Text(l.unlockFilterEmpty, style: style),
              if (running)
                LinearProgressIndicator(
                  minHeight: 2,
                  value: search.completed == 0
                      ? null
                      : search.completed / total,
                ),
              if (!search.finished && !offline && (!empty || failed))
                TextButton.icon(
                  onPressed: running ? search.stop : session.more,
                  icon: Icon(
                    running
                        ? Icons.stop_rounded
                        : failed
                        ? Icons.refresh
                        : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(
                    running
                        ? l.stop
                        : failed
                        ? l.retry
                        : l.unlockFilterMore,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

final unlockStoreProvider = Provider<MediaUnlockStore>(
  (ref) => mediaUnlockStore,
);

final unlockSearchFactoryProvider = Provider(
  (ref) =>
      (
        String profile,
        MediaPlatform platform,
        Map<String, int?> delays,
        MediaUnlockStore store,
      ) => MediaUnlockSearch(
        profile: profile,
        platform: platform,
        delays: delays,
        store: store,
      ),
);

class _Session {
  _Session(this.index, this.search, this.online);
  final UnlockGroups index;
  final MediaUnlockSearch search;
  final bool online;
  Timer? timer;

  void schedule() {
    if (!online || search.finished) return;
    timer ??= Timer(const Duration(milliseconds: 300), () {
      if (!globalState.backgroundMode.value) {
        unawaited(search.start());
      }
    });
  }

  void more() {
    timer?.cancel();
    unawaited(search.start(more: true));
  }

  void pause() {
    timer?.cancel();
    search.stop();
  }

  void dispose() {
    timer?.cancel();
    search.dispose();
  }
}

// The toolbar observes the same search as the content. Only the visible
// content schedules automatic checks, independently of the menu lifetime.
final _sessionProvider = Provider.autoDispose
    .family<_Session?, (String, Group, MediaPlatform)>((ref, key) {
      final (profile, group, platform) = key;
      final store = ref.watch(unlockStoreProvider);
      final ready = store.profile == profile;
      void profileChanged() {
        if ((store.profile == profile) != ready) ref.invalidateSelf();
      }

      store.results.addListener(profileChanged);
      ref.onDispose(() => store.results.removeListener(profileChanged));
      if (!ready) return null;
      final online = ref.watch(runTimeProvider.select((v) => v != null));
      final groups = ref.watch(groupsProvider);
      final settings = ref.read(appSettingProvider);
      final lookup = createDelayLookup(
        groups: groups,
        selectedMap: ref.read(selectedMapProvider),
        delayMap: ref.read(delayDataSourceProvider),
        defaultTestUrl: settings.testUrl,
        overrideTestUrl: settings.overrideTestUrl,
      );
      final index = UnlockGroups(group, groups);
      final search = ref.watch(unlockSearchFactoryProvider)(profile, platform, {
        for (final name in index.nodes) name: lookup(name, group.testUrl),
      }, store);
      final session = _Session(index, search, online);
      ref.onDispose(session.dispose);
      return session;
    });

/// Groups are ordered by opening time. Tabs supply only the active group.
class UnlockFilter extends ConsumerStatefulWidget {
  const UnlockFilter({
    super.key,
    required this.groups,
    required this.builder,
    this.list = false,
  });

  final bool list;
  final List<Group> groups;
  final Widget Function(String? group, Set<String>? matches) builder;

  @override
  ConsumerState<UnlockFilter> createState() => _UnlockFilterState();
}

class _UnlockFilterState extends ConsumerState<UnlockFilter> {
  _Session? _session;

  @override
  void initState() {
    super.initState();
    globalState.backgroundMode.addListener(_activityChanged);
  }

  void _activityChanged() {
    if (globalState.backgroundMode.value) _session?.pause();
  }

  @override
  void dispose() {
    globalState.backgroundMode.removeListener(_activityChanged);
    _session?.timer?.cancel();
    super.dispose();
  }

  Widget _groupSelector(Group group) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          isDense: true,
          value: group.name,
          style: context.textTheme.labelLarge,
          items: [
            for (final item in widget.groups)
              DropdownMenuItem(
                value: item.name,
                child: Text(item.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (name) {
            if (name == null || name == group.name) return;
            ref.read(_listTarget.notifier).focus(name);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.list ? ref.watch(_listTarget) : null;
    final group =
        widget.groups.getGroup(target ?? '') ?? widget.groups.lastOrNull;
    final filters = ref.watch(activeUnlockFiltersProvider);
    final platform = filters[group?.name];
    final profile = ref.watch(currentProfileIdProvider);
    final active =
        PageActivityScope.isActiveOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final session = platform == null || group == null || profile == null
        ? null
        : ref.watch(_sessionProvider((profile, group, platform)));
    if (_session != session) {
      _session?.timer?.cancel();
      _session = session;
    }
    if (active) {
      session?.schedule();
    } else if (session != null) {
      session.timer?.cancel();
      scheduleMicrotask(() {
        if (mounted && identical(_session, session)) session.pause();
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (group != null &&
            widget.groups.length > 1 &&
            ref.watch(unlockPlatformsProvider).isNotEmpty)
          _groupSelector(group),
        Expanded(
          child: session == null
              ? widget.builder(null, null)
              : ValueListenableBuilder<Set<String>>(
                  valueListenable: session.search.matchingNodes,
                  builder: (context, hits, _) {
                    final matches = session.index.match(hits);
                    return UnlockScope(
                      group: group!.name,
                      matches: matches,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          widget.builder(group.name, matches.names),
                          if (hits.isEmpty)
                            Center(
                              child: _DetectionStatus(session, empty: true),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
