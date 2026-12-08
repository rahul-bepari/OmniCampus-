import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../app/theme/tokens.dart';
import '../core/widgets/widgets.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/universities/tenant.dart';

const _tabs = [
  (Icons.home_outlined, Icons.home, 'Home'),
  (Icons.school_outlined, Icons.school, 'Academics'),
  (Icons.explore_outlined, Icons.explore, 'Campus'),
  (Icons.forum_outlined, Icons.forum, 'Community'),
  (Icons.person_outline, Icons.person, 'Profile'),
];

/// Bottom navigation on phones, rail on tablet/desktop (DESIGN.md breakpoints).
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(activeTenantProvider).valueOrNull;
    final unread = ref.watch(unreadCountProvider).valueOrNull ?? 0;
    final wide = MediaQuery.sizeOf(context).width >= OmniBreakpoints.tablet;
    void go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

    final appBar = AppBar(
      title: Row(children: [
        Flexible(child: Text(tenant?.university.shortName ?? 'OmniCampus', overflow: TextOverflow.ellipsis)),
        if (tenant?.university.isDemo ?? false) ...[const SizedBox(width: 8), const DemoBadge()],
      ]),
      actions: [
        IconButton(icon: const Icon(Icons.auto_awesome), tooltip: 'Omni AI assistant', onPressed: () => context.push('/assistant')),
        IconButton(
          tooltip: 'Notifications',
          onPressed: () => context.push('/notifications'),
          icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
        ),
      ],
    );

    final body = Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: OmniBreakpoints.maxContent), child: shell),
    );

    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(children: [
          NavigationRail(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: go,
            extended: MediaQuery.sizeOf(context).width >= OmniBreakpoints.desktop,
            labelType: MediaQuery.sizeOf(context).width >= OmniBreakpoints.desktop ? null : NavigationRailLabelType.all,
            destinations: [for (final t in _tabs) NavigationRailDestination(icon: Icon(t.$1), selectedIcon: Icon(t.$2), label: Text(t.$3))],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: go,
        destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$1), selectedIcon: Icon(t.$2), label: t.$3)],
      ),
    );
  }
}
