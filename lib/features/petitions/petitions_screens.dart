import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';

final _petitionsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('petitions').select('id,status,kind,justification,created_at,student_id,advisor_id,courses(code,title)').eq('university_id', t.universityId).order('created_at', ascending: false));
});

final _petitionProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) async {
  final sb = ref.watch(supabaseProvider);
  final p = await sb.from('petitions').select('id,status,kind,justification,created_at,student_id,advisor_id,courses(code,title)').eq('id', id).single();
  final ev = asRows(await sb.from('petition_events').select('actor_id,action,note,created_at').eq('petition_id', id).order('created_at'));
  return {...p, 'events': ev};
});

final _courseOptionsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('courses').select('id,code,title').eq('university_id', t.universityId).order('code'));
});

const _statusLabels = {'advisor_review': 'Advisor review', 'registrar_review': 'Registrar review', 'approved': 'Approved', 'rejected': 'Rejected', 'withdrawn': 'Withdrawn'};
Color _statusColor(String s) => switch (s) { 'approved' => OmniColors.tertiary, 'rejected' => OmniColors.error, 'withdrawn' => OmniColors.outline, _ => OmniColors.warning };

class PetitionsScreen extends ConsumerWidget {
  const PetitionsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(tenantProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Petitions')),
      floatingActionButton: tenant.isStudent ? FloatingActionButton.extended(onPressed: () => context.push('/petitions/new'), icon: const Icon(Icons.add), label: const Text('New petition')) : null,
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(_petitionsProvider.future),
        child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
          const Text('Official registrar workflow. Every step is recorded and audited. This is separate from private messaging.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 12),
          AsyncBody<List<Json>>(
            value: ref.watch(_petitionsProvider),
            onRetry: () => ref.invalidate(_petitionsProvider),
            isEmpty: (d) => d.isEmpty,
            emptyTitle: 'No petitions',
            builder: (rows) => Column(children: [
              for (final p in rows)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(
                  onTap: () => context.push('/petitions/${p['id']}'),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Prerequisite override · ${(p['courses'] as Json)['code']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(DateFormat('d MMM yyyy').format(DateTime.parse(p['created_at'] as String).toLocal()), style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
                    ])),
                    StatusPill(_statusLabels[p['status']] ?? '${p['status']}', color: _statusColor(p['status'] as String)),
                  ]),
                )),
            ]),
          ),
        ]),
      ),
    );
  }
}

class NewPetitionScreen extends ConsumerStatefulWidget {
  const NewPetitionScreen({super.key});
  @override
  ConsumerState<NewPetitionScreen> createState() => _NewPetitionScreenState();
}

class _NewPetitionScreenState extends ConsumerState<NewPetitionScreen> {
  String? _course;
  final _why = TextEditingController();
  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    final courses = ref.watch(_courseOptionsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Prerequisite override petition')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        AsyncBody<List<Json>>(
          value: courses,
          builder: (list) => DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Course'),
            items: [for (final c in list) DropdownMenuItem(value: c['id'] as String, child: Text('${c['code']} · ${c['title']}'))],
            onChanged: (v) => setState(() => _course = v),
          ),
        ),
        const SizedBox(height: 12),
        TextField(controller: _why, maxLines: 6, maxLength: 3000, decoration: const InputDecoration(labelText: 'Why should this be approved? (min. 20 characters)', alignLabelWithHint: true)),
        const Text('Your assigned advisor reviews first, then the registrar. You will be notified of each step.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
        const SizedBox(height: 16),
        BusyButton(
          label: 'Submit petition',
          onPressed: () async {
            if (_course == null) return showInfo(context, 'Choose a course.');
            if (_why.text.trim().length < 20) return showInfo(context, 'Please explain in at least 20 characters.');
            try {
              final sb = ref.read(supabaseProvider);
              await sb.from('petitions').insert({'university_id': tenant.universityId, 'student_id': sb.auth.currentUser!.id, 'course_id': _course, 'justification': _why.text.trim()});
              ref.invalidate(_petitionsProvider);
              if (context.mounted) context.pop();
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          },
        ),
      ]),
    );
  }
}

class PetitionDetailScreen extends ConsumerWidget {
  const PetitionDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.read(supabaseProvider).auth.currentUser!.id;
    final tenant = ref.watch(tenantProvider);
    Future<void> act(String action, {String? note}) async {
      try {
        await ref.read(supabaseProvider).rpc('advance_petition', params: {'p_petition': id, 'p_action': action, 'p_note': note});
        ref.invalidate(_petitionProvider(id));
        ref.invalidate(_petitionsProvider);
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Petition')),
      body: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        AsyncBody<Json>(
          value: ref.watch(_petitionProvider(id)),
          onRetry: () => ref.invalidate(_petitionProvider(id)),
          builder: (p) {
            final status = p['status'] as String;
            final actions = <Widget>[];
            if (p['advisor_id'] == me && status == 'advisor_review') {
              actions.addAll([BusyButton(label: 'Approve & forward to registrar', onPressed: () => act('advisor_approve')), BusyButton(outlined: true, label: 'Reject', onPressed: () => act('advisor_reject'))]);
            }
            if (tenant.isAdmin && status == 'registrar_review') {
              actions.addAll([BusyButton(label: 'Approve (registrar)', onPressed: () => act('registrar_approve')), BusyButton(outlined: true, label: 'Reject', onPressed: () => act('registrar_reject'))]);
            }
            if (p['student_id'] == me && (status == 'advisor_review' || status == 'registrar_review')) {
              actions.add(BusyButton(outlined: true, label: 'Withdraw', onPressed: () => act('withdraw')));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text('${(p['courses'] as Json)['code']} · ${(p['courses'] as Json)['title']}', style: Theme.of(context).textTheme.titleMedium)), StatusPill(_statusLabels[status] ?? status, color: _statusColor(status))]),
              const SizedBox(height: 12),
              OmniCard(child: Text(p['justification'] as String)),
              const SectionHeader('History'),
              for (final e in (p['events'] as List).cast<Json>())
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.history, size: 18),
                  title: Text((e['action'] as String).replaceAll('_', ' ')),
                  subtitle: Text(DateFormat('d MMM yyyy HH:mm').format(DateTime.parse(e['created_at'] as String).toLocal())),
                ),
              if ((p['events'] as List).isEmpty) const Text('Submitted. Awaiting advisor review.', style: TextStyle(color: OmniColors.outline)),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
              const SizedBox(height: 8),
              const Text('Approval of an override does not enrol you automatically; the registrar completes enrolment.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
            ]);
          },
        ),
      ]),
    );
  }
}
