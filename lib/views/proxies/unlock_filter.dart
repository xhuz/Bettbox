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
    final String? group;
    if (tab) {
      final state = ref.watch(proxiesTabControllerStateProvider);
      group = state.a.contains(state.b) ? state.b : state.a.firstOrNull;
    } else {
      final state = ref.watch(proxiesListStateProvider);
      final names = state.currentUnfoldSet.where(
        (n) => state.groups.getGroup(n) != null,
      );
      final target = ref.watch(_listTarget);
      group = names.contains(target) ? target : names.lastOrNull;
    }
    if (group == null) return const SizedBox.shrink();
    final current = ref.watch(activeUnlockFiltersProvider)[group];
    final options = <MediaPlatform?>[null, ...platforms];
    return PopupMenuButton<int>(
      tooltip: '${appLocalizations.proxyUnlockTags} · $group',
      icon: current == null
          ? const Icon(Icons.filter_list_rounded)
          : mediaPlatformIcon(context, current, size: 22),
      onSelected: (i) {
        if (ref.read(currentProfileIdProvider) == profile) {
          ref
              .read(unlockSelectionsProvider.notifier)
              .select(group!, options[i]);
        }
      },
      itemBuilder: (context) => [
        for (final (i, platform) in options.indexed)
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                if (platform == null)
                  const Icon(Icons.filter_list_rounded, size: 18)
                else
                  mediaPlatformIcon(context, platform, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    platform?.defaultName ?? appLocalizations.categoryAll,
                  ),
                ),
                if (current == platform) const Icon(Icons.check, size: 18),
              ],
            ),
          ),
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

class _Progress extends StatelessWidget {
  const _Progress(this.search, this.online);
  final MediaUnlockSearch search;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final total = search.candidates.length;
    final count = search.hits.length;
    final colors = context.colorScheme;
    final message = switch (true) {
      _ when total == 0 => appLocalizations.unlockFilterEmpty,
      _ when !online && !search.finished =>
        appLocalizations.unlockFilterOffline,
      _ when search.unavailable => appLocalizations.testFailed,
      _ when search.finished && count == 0 =>
        appLocalizations.unlockFilterEmpty,
      _ => '${appLocalizations.mediaUnlocked} $count',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  total == 0
                      ? message
                      : '$message  ·  ${appLocalizations.unlockFilterChecked} ${search.completed}/$total',
                  style: context.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (!search.finished && online)
                TextButton.icon(
                  onPressed: search.running
                      ? search.stop
                      : () => search.start(more: true),
                  icon: Icon(
                    search.running
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(
                    search.running
                        ? appLocalizations.stop
                        : search.unavailable
                        ? appLocalizations.retry
                        : appLocalizations.unlockFilterMore,
                  ),
                )
              else
                const SizedBox(height: 36),
            ],
          ),
          if (search.running)
            LinearProgressIndicator(
              minHeight: 2,
              value: search.completed == 0 ? null : search.completed / total,
              borderRadius: BorderRadius.circular(2),
            ),
        ],
      ),
    );
  }
}

final unlockStoreProvider = Provider<MediaUnlockStore>(
  (ref) => mediaUnlockStore,
);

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
  late final MediaUnlockStore _store;
  MediaPlatform? _platform;
  Group? _group;
  late UnlockGroups _index;
  MediaUnlockSearch? _search;
  Timer? _start;
  String? _profile;
  bool _online = false;

  @override
  void initState() {
    super.initState();
    _store = ref.read(unlockStoreProvider);
    globalState.backgroundMode.addListener(_activityChanged);
    _store.results.addListener(_onStoreChanged);
  }

  void _activityChanged() {
    if (globalState.backgroundMode.value) {
      _start?.cancel();
      _search?.stop();
    }
  }

  void _onStoreChanged() {
    if (_platform != null && (_store.profile != _profile || _search == null)) {
      setState(_reset);
    }
  }

  void _reset() {
    _start?.cancel();
    _search?.dispose();
    _search = null;
  }

  @override
  void dispose() {
    globalState.backgroundMode.removeListener(_activityChanged);
    _store.results.removeListener(_onStoreChanged);
    _reset();
    super.dispose();
  }

  MediaUnlockSearch _create(
    String profile,
    MediaPlatform platform,
    Group group,
  ) {
    final groups = ref.read(groupsProvider);
    final settings = ref.read(appSettingProvider);
    final lookup = createDelayLookup(
      groups: groups,
      selectedMap: ref.read(selectedMapProvider),
      delayMap: ref.read(delayDataSourceProvider),
      defaultTestUrl: settings.testUrl,
      overrideTestUrl: settings.overrideTestUrl,
    );
    _index = UnlockGroups(group, groups);
    final delays = {
      for (final name in _index.nodes) name: lookup(name, group.testUrl),
    };
    final search = MediaUnlockSearch(
      profile: profile,
      platform: platform,
      delays: delays,
      store: _store,
    );
    _start = Timer(const Duration(milliseconds: 300), () {
      if (_online && !globalState.backgroundMode.value) {
        unawaited(search.start());
      }
    });
    return search;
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
    // A nested group's members can change without changing the root selector.
    if (platform != null) {
      ref.listen(groupsProvider, (_, _) => setState(_reset));
    }
    final profile = ref.watch(currentProfileIdProvider);
    final active =
        PageActivityScope.isActiveOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final online = ref.watch(runTimeProvider.select((v) => v != null));
    if (profile != _profile ||
        platform != _platform ||
        group != _group ||
        _online != online) {
      _reset();
    }
    _platform = platform;
    _group = group;
    if (!active) {
      _start?.cancel();
      final paused = _search;
      if (paused != null) {
        scheduleMicrotask(() {
          if (mounted && identical(_search, paused)) paused.stop();
        });
      }
    }
    _online = online;
    _profile = profile;
    if (platform != null &&
        group != null &&
        profile != null &&
        active &&
        profile == _store.profile) {
      _search ??= _create(profile, platform, group);
    }
    final search = _search;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (group != null &&
            widget.groups.length > 1 &&
            widget.groups.any((g) => filters.containsKey(g.name)))
          _groupSelector(group),
        if (platform != null && search == null && active)
          const LinearProgressIndicator(minHeight: 2),
        if (search != null)
          ListenableBuilder(
            listenable: search,
            builder: (context, _) => search.finished && search.hits.isNotEmpty
                ? const SizedBox.shrink()
                : _Progress(search, online),
          ),
        Expanded(
          child: search == null
              ? widget.builder(null, null)
              : ValueListenableBuilder<Set<String>>(
                  valueListenable: search.matchingNodes,
                  builder: (context, hits, _) {
                    final matches = _index.match(hits);
                    return UnlockScope(
                      group: group!.name,
                      matches: matches,
                      child: widget.builder(group.name, matches.names),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
