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

class UnlockFilterBar extends StatelessWidget {
  const UnlockFilterBar({
    super.key,
    required this.platforms,
    required this.selected,
    required this.onSelect,
  });

  final List<MediaPlatform> platforms;
  final MediaPlatform? selected;
  final ValueChanged<MediaPlatform?> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          for (final platform in <MediaPlatform?>[null, ...platforms])
            ChoiceChip(
              showCheckmark: false,
              selected: selected == platform,
              onSelected: (value) => onSelect(value ? platform : null),
              avatar: platform == null
                  ? const Icon(Icons.tune_rounded, size: 16)
                  : mediaPlatformIcon(context, platform, size: 16),
              label: Text(
                platform?.defaultName ?? appLocalizations.categoryAll,
              ),
              labelStyle: context.textTheme.labelMedium?.copyWith(
                color: selected == platform
                    ? colors.onSecondaryContainer
                    : colors.onSurfaceVariant,
              ),
              shape: const StadiumBorder(),
              side: BorderSide(
                color: selected == platform
                    ? Colors.transparent
                    : colors.outlineVariant,
              ),
              selectedColor: colors.secondaryContainer,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
        ],
      ),
    );
  }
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
  const UnlockFilter({super.key, required this.groups, required this.builder});

  final List<Group> groups;
  final Widget Function(String? group, Set<String>? matches) builder;

  @override
  ConsumerState<UnlockFilter> createState() => _UnlockFilterState();
}

class _UnlockFilterState extends ConsumerState<UnlockFilter> {
  late final MediaUnlockStore _store;
  MediaPlatform? _platform;
  String? _target;
  MediaUnlockSearch? _search;
  Timer? _start;
  String? _profile;
  bool _online = false;

  Group? get _group =>
      widget.groups.getGroup(_target ?? '') ?? widget.groups.lastOrNull;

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
      setState(() {
        if (_store.profile != _profile) _platform = null;
      });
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
    final delays = <String, int?>{};
    for (final proxy in group.all) {
      final name = proxy.name;
      if (name.isEmpty ||
          groups.getGroup(name) != null ||
          const {
            'DIRECT',
            'REJECT',
            'REJECT-DROP',
            'PASS',
          }.contains(name.toUpperCase()) ||
          const {
            'REJECT',
            'REJECTDROP',
            'DIRECT',
            'PASS',
            'DNS',
            'COMPATIBLE',
            'REMATCH',
          }.contains(proxy.type.toUpperCase())) {
        continue;
      }
      delays.putIfAbsent(name, () => lookup(name, group.testUrl));
    }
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

  @override
  void didUpdateWidget(UnlockFilter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous =
        oldWidget.groups.getGroup(_target ?? '') ?? oldWidget.groups.lastOrNull;
    if (widget.groups.lastOrNull?.name != oldWidget.groups.lastOrNull?.name ||
        widget.groups.getGroup(_target ?? '') == null) {
      _target = null;
    }
    if (previous != _group) _reset();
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
            setState(() {
              _reset();
              _target = name;
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final platforms = ref.watch(
      appSettingProvider.select(
        (s) => s.showProxyUnlockTags
            ? s.proxyUnlockPlatforms
            : const <MediaPlatform>[],
      ),
    );
    final profile = ref.watch(currentProfileIdProvider);
    final active =
        PageActivityScope.isActiveOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final online = ref.watch(runTimeProvider.select((v) => v != null));
    if (profile != _profile || !platforms.contains(_platform)) {
      _platform = null;
      _target = null;
    }
    if (_platform == null ||
        _search?.platform != _platform ||
        _online != online) {
      _reset();
    }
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
    if (platforms.isEmpty || profile == null) return widget.builder(null, null);
    final platform = _platform;
    final group = _group;
    if (platform != null &&
        group != null &&
        active &&
        profile == _store.profile) {
      _search ??= _create(profile, platform, group);
    }
    final search = _search;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: UnlockFilterBar(
            platforms: platforms,
            selected: platform,
            onSelect: (p) => setState(() => _platform = p),
          ),
        ),
        if (platform != null && group != null && widget.groups.length > 1)
          _groupSelector(group),
        if (platform != null && search == null && active)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text(
              group == null
                  ? appLocalizations.unlockFilterExpand
                  : appLocalizations.unlockFilterOffline,
              style: context.textTheme.bodySmall,
            ),
          ),
        if (search != null)
          ListenableBuilder(
            listenable: search,
            builder: (context, _) => _Progress(search, online),
          ),
        Expanded(
          child: search == null
              ? widget.builder(null, null)
              : ValueListenableBuilder<Set<String>>(
                  valueListenable: search.matchingNodes,
                  builder: (context, matches, _) =>
                      widget.builder(group?.name, matches),
                ),
        ),
      ],
    );
  }
}
