import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

final notificationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final rows = await ref.watch(supabaseProvider).from('notifications').select('id,category,title,body,deep_link,read_at,created_at').eq('university_id', t.universityId).order('created_at', ascending: false).limit(50);
  return asRows(rows);
});

final unreadCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final t = ref.watch(activeTenantProvider).valueOrNull;
  if (t == null) return 0;
  final rows = await ref.watch(supabaseProvider).from('notifications').select('id').eq('university_id', t.universityId).isFilter('read_at', null).limit(99);
  return rows.length;
});

const _categories = {
  'academic': 'Academic', 'assignment': 'Assignments', 'exam': 'Exams', 'announcement': 'Official announcements',
  'community': 'Community', 'event': 'Campus events', 'reminder': 'Reminders',
};

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sb = ref.read(supabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Preferences',
            icon: const Icon(Icons.tune),
            onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => const _Prefs()),
          ),
          IconButton(
            tooltip: 'Mark all read',
            icon: const Icon(Icons.done_all),
            onPressed: () async {
              try {
                await sb.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).isFilter('read_at', null);
                ref.invalidate(notificationsProvider);
                ref.invalidate(unreadCountProvider);
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(notificationsProvider.future),
        child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          AsyncBody<List<Json>>(
            value: ref.watch(notificationsProvider),
            onRetry: () => ref.invalidate(notificationsProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No notifications',
            builder: (rows) => Column(children: [
              for (final n in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OmniCard(
                    onTap: () async {
                      if (n['read_at'] == null) {
                        await sb.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('id', n['id']);
                        ref.invalidate(notificationsProvider);
                        ref.invalidate(unreadCountProvider);
                      }
                      final link = n['deep_link'] as String?;
                      if (link != null && link.startsWith('/') && !link.startsWith('/announcements') && context.mounted) context.push(link);
                    },
                    child: Row(children: [
                      Icon(n['read_at'] == null ? Icons.circle : Icons.circle_outlined, size: 10, color: OmniColors.primaryContainer),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n['title'] as String, style: TextStyle(fontWeight: n['read_at'] == null ? FontWeight.w700 : FontWeight.w500)),
                        Text('${_categories[n['category']] ?? n['category']} · ${DateFormat('d MMM HH:mm').format(DateTime.parse(n['created_at'] as String).toLocal())}', style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
                      ])),
                    ]),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Prefs extends ConsumerStatefulWidget {
  const _Prefs();
  @override
  ConsumerState<_Prefs> createState() => _PrefsState();
}

class _PrefsState extends ConsumerState<_Prefs> {
  final Map<String, bool> _enabled = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = asRows(await ref.read(supabaseProvider).from('notification_preferences').select('category,enabled'));
      for (final r in rows) {
        _enabled[r['category'] as String] = r['enabled'] as bool;
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(OmniSpace.lg),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Notification categories', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text('Lock-screen previews are off by default so private details are not shown on a locked device.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
            if (!_loaded) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            if (_loaded)
              for (final c in _categories.entries)
                SwitchListTile(
                  title: Text(c.value),
                  value: _enabled[c.key] ?? true,
                  onChanged: (v) async {
                    final prev = _enabled[c.key] ?? true;
                    setState(() => _enabled[c.key] = v);
                    try {
                      final sb = ref.read(supabaseProvider);
                      await sb.from('notification_preferences').upsert({'user_id': sb.auth.currentUser!.id, 'category': c.key, 'enabled': v}, onConflict: 'user_id,category');
                    } catch (e) {
                      if (mounted) {
                        setState(() => _enabled[c.key] = prev);
                        showError(context, e);
                      }
                    }
                  },
                ),
            const SizedBox(height: 8),
            const UnavailableCard(title: 'Push delivery', requirement: 'Requires a Firebase project and FCM credentials (docs/INTEGRATIONS.md). In-app notifications work without it.', icon: Icons.notifications_off_outlined),
          ]),
        ),
      );
}
