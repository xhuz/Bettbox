import 'package:bett_box/models/models.dart';

/// Index reachable groups once per search. A leaf may appear directly and
/// through several groups, including overlapping automatic selectors.
class UnlockGroups {
  UnlockGroups(Group root, List<Group> groups) {
    final pending = [root];
    final visited = <String>{};
    final parents = <String, Set<String>>{};
    while (pending.isNotEmpty) {
      final group = pending.removeLast();
      if (!visited.add(group.name)) continue;
      for (final proxy in group.all) {
        final name = proxy.name;
        final child = groups.getGroup(name);
        if (child != null) {
          pending.add(child);
        } else if (name.isEmpty ||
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
              'SELECTOR',
              'URLTEST',
              'FALLBACK',
              'LOADBALANCE',
            }.contains(proxy.type.toUpperCase())) {
          continue;
        } else {
          nodes.add(name);
        }
        (parents[name] ??= {}).add(group.name);
      }
    }
    for (final node in nodes) {
      final ancestors = <String>{};
      final queue = [node];
      while (queue.isNotEmpty) {
        for (final parent in parents[queue.removeLast()] ?? const <String>{}) {
          if (ancestors.add(parent)) queue.add(parent);
        }
      }
      for (final name in ancestors) {
        totals.update(name, (n) => n + 1, ifAbsent: () => 1);
      }
      _ancestors[node] = ancestors;
    }
  }

  final nodes = <String>{};
  final totals = <String, int>{};
  final _ancestors = <String, Set<String>>{};

  UnlockMatches match(Set<String> hits) {
    final counts = <String, int>{};
    for (final node in hits) {
      for (final name in _ancestors[node] ?? const <String>{}) {
        counts.update(name, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return UnlockMatches({...hits, ...counts.keys}, counts, totals);
  }
}

class UnlockMatches {
  const UnlockMatches(this.names, this.counts, this.totals);

  final Set<String> names;
  final Map<String, int> counts;
  final Map<String, int> totals;

  Group filter(Group group) => group.copyWith(
    all: group.all.where((p) => names.contains(p.name)).toList(),
  );
}
