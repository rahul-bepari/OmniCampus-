import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../academics/data.dart';
import '../planner/planner_screen.dart';
import '../transcript/transcript_repository.dart';
import '../transcript/transcript_screen.dart';
import '../universities/tenant.dart';

final _profileNameProvider = FutureProvider.autoDispose<String>((ref) async {
  final sb = ref.watch(supabaseProvider);
  final r = await sb.from('user_profiles').select('display_name').eq('user_id', sb.auth.currentUser!.id).maybeSingle();
  return (r?['display_name'] as String?) ?? 'there';
});

final _announcementsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('announcements').select('id,title,body,published_at').eq('university_id', t.universityId).order('published_at', ascending: false).limit(3));
});

final _eventsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  return asRows(await ref.watch(supabaseProvider).from('campus_events').select('id,title,starts_at').eq('university_id', t.universityId).gte('starts_at', DateTime.now().toUtc().toIso8601String()).order('starts_at').limit(3));
});

/// Each section loads independently, so one failing query never blanks the dashboard.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(tenantProvider);
    final term = ref.watch(currentTermProvider).valueOrNull;
    final name = ref.watch(_profileNameProvider).valueOrNull;
    final fmt = DateFormat('EEE d MMM, HH:mm');
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(timetableProvider);
        ref.invalidate(assignmentsProvider);
        ref.invalidate(_announcementsProvider);
        ref.invalidate(_eventsProvider);
        ref.invalidate(tasksProvider);
        ref.invalidate(transcriptProvider);
        await ref.read(timetableProvider.future);
      },
      child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        Text('${_greeting()}, ${name?.split(' ').first ?? ''}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5)),
        Text('${DateFormat('EEEE, d MMMM').format(DateTime.now())}${term == null ? '' : '  ·  ${term['name']}'}', style: const TextStyle(color: OmniColors.onSurfaceVariant)),
        const TranscriptPromptCard(),
        const SectionHeader('Today’s classes'),
        AsyncBody<List<ClassSlot>>(
          value: ref.watch(todayClassesProvider),
          onRetry: () => ref.invalidate(timetableProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No classes today',
          builder: (slots) => Column(children: [
            for (final c in slots)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  accentBar: OmniColors.primaryContainer,
                  onTap: () => context.go('/academics?tab=timetable'),
                  child: Row(children: [
                    SizedBox(width: 92, child: Text('${c.start}–${c.end}', style: const TextStyle(fontFeatures: tabularFigures, fontWeight: FontWeight.w600))),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c.courseCode} · ${c.courseTitle}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (c.room != null) Text(c.room!, style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                    ])),
                  ]),
                ),
              ),
          ]),
        ),
        SectionHeader('Upcoming deadlines', trailing: TextButton(onPressed: () => context.go('/academics?tab=assignments'), child: const Text('All'))),
        AsyncBody<List<AssignmentItem>>(
          value: ref.watch(assignmentsProvider),
          onRetry: () => ref.invalidate(assignmentsProvider),
          isEmpty: (d) => d.where((a) => !a.submitted && a.due.isAfter(DateTime.now())).isEmpty,
          emptyTitle: 'No upcoming deadlines',
          builder: (all) => Column(children: [
            for (final a in all.where((a) => !a.submitted && a.due.isAfter(DateTime.now())).take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  accentBar: a.isExam ? OmniColors.error : OmniColors.warning,
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${a.courseCode} · ${fmt.format(a.due)}', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                    ])),
                    StatusPill(a.isExam ? 'Exam' : 'Official', color: a.isExam ? OmniColors.error : OmniColors.warning),
                  ]),
                ),
              ),
          ]),
        ),
        SectionHeader('My tasks', trailing: TextButton(onPressed: () => context.push('/planner'), child: const Text('Open'))),
        AsyncBody<List<TaskItem>>(
          value: ref.watch(tasksProvider),
          onRetry: () => ref.invalidate(tasksProvider),
          isEmpty: (d) => d.where((t) => !t.done).isEmpty,
          emptyTitle: 'No open tasks',
          builder: (all) => Column(children: [
            for (final t in all.where((t) => !t.done).take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(onTap: () => context.push('/planner'), child: Row(children: [
                  const Icon(Icons.radio_button_unchecked, size: 18),
                  const SizedBox(width: 12),
                  Expanded(child: Text(t.title)),
                  const StatusPill('Personal', color: OmniColors.violet),
                ])),
              ),
          ]),
        ),
        const SectionHeader('Official announcements'),
        AsyncBody<List<Json>>(
          value: ref.watch(_announcementsProvider),
          onRetry: () => ref.invalidate(_announcementsProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No announcements',
          builder: (rows) => Column(children: [
            for (final a in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [const StatusPill('Official', color: OmniColors.tertiary), const SizedBox(width: 8), Text(DateFormat('d MMM').format(DateTime.parse(a['published_at'] as String).toLocal()), style: const TextStyle(color: OmniColors.outline, fontSize: 12))]),
                    const SizedBox(height: 6),
                    Text(a['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(a['body'] as String, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: OmniColors.onSurfaceVariant)),
                  ]),
                ),
              ),
          ]),
        ),
        const SectionHeader('Campus events'),
        AsyncBody<List<Json>>(
          value: ref.watch(_eventsProvider),
          onRetry: () => ref.invalidate(_eventsProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No upcoming events',
          builder: (rows) => Column(children: [
            for (final e in rows)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: OmniCard(child: Row(children: [
                Expanded(child: Text(e['title'] as String)),
                Text(fmt.format(DateTime.parse(e['starts_at'] as String).toLocal()), style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
              ]))),
          ]),
        ),
        const SizedBox(height: OmniSpace.lg),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: () => context.push('/assistant'), icon: const Icon(Icons.auto_awesome, size: 16), label: const Text('Ask Omni AI')),
          OutlinedButton.icon(onPressed: () => context.push('/messages'), icon: const Icon(Icons.lock_outline, size: 16), label: const Text('Messages')),
          OutlinedButton.icon(onPressed: () => context.push('/petitions'), icon: const Icon(Icons.assignment_outlined, size: 16), label: const Text('Petitions')),
          if (tenant.isAdmin) OutlinedButton.icon(onPressed: () => context.push('/admin'), icon: const Icon(Icons.admin_panel_settings_outlined, size: 16), label: const Text('Administration')),
        ]),
        const SizedBox(height: OmniSpace.lg),
      ]),
    );
  }
}
