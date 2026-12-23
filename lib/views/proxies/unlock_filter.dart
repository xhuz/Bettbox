import 'package:bett_box/common/common.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/pages/media_unlock.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show setEquals;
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
    return CommonPopupBox(
      targetBuilder: (open) => IconButton(
        tooltip: '${appLocalizations.proxyUnlockTags} · $name',
        onPressed: () => open(offset: const Offset(0, 20)),
        icon: current == null
            ? const Icon(Icons.filter_list_rounded)
            : mediaPlatformIcon(context, current, size: 22),
      ),
      popup: CommonPopupMenu(
        scrollable: true,
        items: [
          for (final platform in <MediaPlatform?>[null, ...platforms])
            PopupMenuItemData(
              label: platform?.defaultName ?? appLocalizations.categoryAll,
              icon: platform == null ? Icons.filter_list_rounded : null,
              leading: platform == null
                  ? null
                  : mediaPlatformIcon(context, platform, size: 20),
              trailing: current == platform
                  ? const AppIcon(Icons.check, size: 18)
                  : null,
              onPressed: () {
                if (!context.mounted ||
                    ref.read(currentProfileIdProvider) != profile) {
                  return;
                }
                ref
                    .read(unlockSelectionsProvider.notifier)
                    .select(name, platform);
              },
            ),
        ],
      ),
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

final unlockStoreProvider = Provider<MediaUnlockStore>(
  (ref) => mediaUnlockStore,
);

final _indexProvider = Provider.autoDispose.family<UnlockGroups, Group>(
  (ref, group) => UnlockGroups(group, ref.watch(groupsProvider)),
);

// Keep the group index across batch updates. Only a change in matching leaves
// needs to rebuild the filtered cards.
final _matchesProvider = Provider.autoDispose
    .family<ValueNotifier<UnlockMatches>, (String, Group, MediaPlatform)>((
      ref,
      key,
    ) {
      final (profile, group, platform) = key;
      final index = ref.watch(_indexProvider(group));
      final store = ref.watch(unlockStoreProvider);
      final matches = ValueNotifier(index.match(const {}));
      Set<String> previous = const {};
      void refresh() {
        final results = store.results.value;
        final hits = <String>{
          if (store.profile == profile)
            for (final node in index.nodes)
              if (results[node]?[platform]?.status ==
                  MediaUnlockStatus.unlocked)
                node,
        };
        if (setEquals(previous, hits)) return;
        previous = hits;
        matches.value = index.match(hits);
      }

      refresh();
      store.results.addListener(refresh);
      ref.onDispose(() {
        store.results.removeListener(refresh);
        matches.dispose();
      });
      return matches;
    });

class _EmptyMatches extends StatelessWidget {
  const _EmptyMatches();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            appLocalizations.unlockFilterEmpty,
            style: context.textTheme.bodyMedium?.toLight,
          ),
          TextButton.icon(
            onPressed: () => showExtend(
              context,
              builder: (_, type) => MediaUnlockPage(type: type),
            ),
            icon: const AppIcon(Icons.wifi_tethering_rounded),
            label: Text(appLocalizations.mediaUnlock),
          ),
        ],
      ),
    );
  }
}

/// Groups are ordered by opening time. Tabs supply only the active group.
class UnlockFilter extends ConsumerWidget {
  const UnlockFilter({
    super.key,
    required this.groups,
    required this.builder,
    this.list = false,
  });

  final bool list;
  final List<Group> groups;
  final Widget Function(String? group, Set<String>? matches) builder;

  Widget _groupSelector(BuildContext context, WidgetRef ref, Group group) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          isDense: true,
          value: group.name,
          style: context.textTheme.labelLarge,
          items: [
            for (final item in groups)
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
  Widget build(BuildContext context, WidgetRef ref) {
    final target = list ? ref.watch(_listTarget) : null;
    final group = groups.getGroup(target ?? '') ?? groups.lastOrNull;
    final platform = ref.watch(activeUnlockFiltersProvider)[group?.name];
    final profile = ref.watch(currentProfileIdProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (group != null &&
            groups.length > 1 &&
            ref.watch(unlockPlatformsProvider).isNotEmpty)
          _groupSelector(context, ref, group),
        Expanded(
          child: platform == null || group == null || profile == null
              ? builder(null, null)
              : ValueListenableBuilder<UnlockMatches>(
                  valueListenable: ref.watch(
                    _matchesProvider((profile, group, platform)),
                  ),
                  builder: (context, matches, _) => UnlockScope(
                    group: group.name,
                    matches: matches,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        builder(group.name, matches.names),
                        if (matches.names.isEmpty) const _EmptyMatches(),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
