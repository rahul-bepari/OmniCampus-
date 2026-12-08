import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

final _locationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('campus_locations').select('id,name,category,room,step_free').eq('university_id', t.universityId).order('name'));
});
final _eventsAllProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('campus_events').select('id,title,description,starts_at').eq('university_id', t.universityId).gte('starts_at', DateTime.now().toUtc().toIso8601String()).order('starts_at'));
});
final _libraryProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('library_items').select('id,title,author,available_copies').eq('university_id', t.universityId).order('title'));
});
final _careersProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('career_opportunities').select('id,title,organization,kind,deadline,eligibility,url').eq('university_id', t.universityId).order('deadline', nullsFirst: false));
});
final _savedProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  final rows = asRows(await ref.watch(supabaseProvider).from('saved_opportunities').select('opportunity_id'));
  return rows.map((r) => r['opportunity_id'] as String).toSet();
});

class CampusScreen extends StatelessWidget {
  const CampusScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: const [
          TabBar(tabs: [Tab(text: 'Directory'), Tab(text: 'Events'), Tab(text: 'Library'), Tab(text: 'Careers')]),
          Expanded(child: TabBarView(children: [_Directory(), _Events(), _Library(), _Careers()])),
        ]),
      );
}

class _Directory extends ConsumerStatefulWidget {
  const _Directory();
  @override
  ConsumerState<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends ConsumerState<_Directory> {
  String _q = '';
  String? _cat;
  bool _stepFree = false;
  static const _icons = {'building': Icons.domain, 'library': Icons.local_library, 'dining': Icons.restaurant, 'service': Icons.support_agent, 'health': Icons.health_and_safety, 'transit': Icons.directions_bus, 'other': Icons.place};
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search buildings, rooms, services'), onChanged: (v) => setState(() => _q = v)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final c in _icons.keys.where((k) => k != 'other')) FilterChip(label: Text(c[0].toUpperCase() + c.substring(1)), selected: _cat == c, onSelected: (s) => setState(() => _cat = s ? c : null)),
          FilterChip(avatar: const Icon(Icons.accessible, size: 16), label: const Text('Step-free'), selected: _stepFree, onSelected: (s) => setState(() => _stepFree = s)),
        ]),
        const SizedBox(height: 12),
        AsyncBody<List<Json>>(
          value: ref.watch(_locationsProvider),
          onRetry: () => ref.invalidate(_locationsProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No locations published yet',
          builder: (all) {
            final shown = all.where((l) => (_q.isEmpty || (l['name'] as String).toLowerCase().contains(_q.toLowerCase())) && (_cat == null || l['category'] == _cat) && (!_stepFree || l['step_free'] == true)).toList();
            if (shown.isEmpty) return const EmptyState(title: 'No matches', icon: Icons.search_off);
            return Column(children: [
              for (final l in shown)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
                  Icon(_icons[l['category']] ?? Icons.place),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)), if (l['room'] != null) Text(l['room'] as String, style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13))])),
                  if (l['step_free'] == true) const Icon(Icons.accessible, size: 18, color: OmniColors.tertiary),
                ]))),
            ]);
          },
        ),
        const SectionHeader('Live campus data'),
        const UnavailableCard(title: 'Turn-by-turn navigation, transit & occupancy', requirement: 'Needs coordinates, a map provider key, and a transit/IoT feed from your university (docs/INTEGRATIONS.md).', icon: Icons.map_outlined),
      ]);
}

class _Events extends ConsumerWidget {
  const _Events();
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        AsyncBody<List<Json>>(
          value: ref.watch(_eventsAllProvider),
          onRetry: () => ref.invalidate(_eventsAllProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No upcoming events',
          builder: (rows) => Column(children: [
            for (final e in rows)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(DateFormat('EEE d MMM, HH:mm').format(DateTime.parse(e['starts_at'] as String).toLocal()), style: const TextStyle(color: OmniColors.primary, fontSize: 13)),
                if (e['description'] != null) Text(e['description'] as String, style: const TextStyle(color: OmniColors.onSurfaceVariant)),
              ]))),
          ]),
        ),
      ]);
}

class _Library extends ConsumerStatefulWidget {
  const _Library();
  @override
  ConsumerState<_Library> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<_Library> {
  String _q = '';
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search the catalogue'), onChanged: (v) => setState(() => _q = v)),
        const SizedBox(height: 12),
        AsyncBody<List<Json>>(
          value: ref.watch(_libraryProvider),
          onRetry: () => ref.invalidate(_libraryProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No catalogue items',
          builder: (all) {
            final shown = all.where((i) => _q.isEmpty || '${i['title']} ${i['author']}'.toLowerCase().contains(_q.toLowerCase())).toList();
            return Column(children: [
              for (final i in shown)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(i['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)), if (i['author'] != null) Text(i['author'] as String, style: const TextStyle(color: OmniColors.onSurfaceVariant))])),
                  StatusPill('${i['available_copies']} copies', color: (i['available_copies'] as int) > 0 ? OmniColors.tertiary : OmniColors.warning),
                ]))),
            ]);
          },
        ),
        const SizedBox(height: 12),
        const UnavailableCard(title: 'Borrowing & loan records', requirement: 'Needs your library system integration. Availability above is the catalogue value uploaded by your university.', icon: Icons.local_library_outlined),
      ]);
}

class _Careers extends ConsumerWidget {
  const _Careers();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(_savedProvider).valueOrNull ?? {};
    return ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
      AsyncBody<List<Json>>(
        value: ref.watch(_careersProvider),
        onRetry: () => ref.invalidate(_careersProvider),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No opportunities listed',
        builder: (rows) => Column(children: [
          for (final o in rows)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Flexible(child: Text(o['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600))), const SizedBox(width: 8), StatusPill(o['kind'] as String, color: OmniColors.violet)]),
                Text('${o['organization']}${o['deadline'] != null ? ' · deadline ${o['deadline']}' : ''}', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                if (o['eligibility'] != null) Text('Eligibility: ${o['eligibility']}', style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
              ])),
              IconButton(
                tooltip: saved.contains(o['id']) ? 'Remove from saved' : 'Save',
                icon: Icon(saved.contains(o['id']) ? Icons.bookmark : Icons.bookmark_border),
                onPressed: () async {
                  final sb = ref.read(supabaseProvider);
                  try {
                    if (saved.contains(o['id'])) {
                      await sb.from('saved_opportunities').delete().eq('opportunity_id', o['id']);
                    } else {
                      await sb.from('saved_opportunities').insert({'user_id': sb.auth.currentUser!.id, 'opportunity_id': o['id']});
                    }
                    ref.invalidate(_savedProvider);
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
              ),
            ]))),
        ]),
      ),
    ]);
  }
}
