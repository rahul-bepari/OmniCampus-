import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../../core/data/providers.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';
import '../transcript/cgpa_engine.dart';
import '../transcript/transcript_repository.dart';
import '../transcript/transcript_screen.dart';
import 'data.dart';
import 'personal_classes.dart';

const _tabNames = ['overview', 'cgpa', 'timetable', 'courses', 'assignments', 'results', 'attendance'];

class AcademicsScreen extends StatelessWidget {
  const AcademicsScreen({super.key, this.initialTab});
  final String? initialTab;
  @override
  Widget build(BuildContext context) {
    final idx = _tabNames.indexOf(initialTab ?? 'overview');
    return DefaultTabController(
      length: _tabNames.length,
      initialIndex: idx < 0 ? 0 : idx,
      child: Column(children: [
        const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
          Tab(text: 'Overview'), Tab(text: 'CGPA'), Tab(text: 'Timetable'), Tab(text: 'Courses'),
          Tab(text: 'Assignments & Exams'), Tab(text: 'Results'), Tab(text: 'Attendance'),
        ]),
        const Expanded(
          child: TabBarView(children: [_Overview(), CgpaTab(), _Timetable(), _Courses(), _Assignments(), _Results(), _Attendance()]),
        ),
      ]),
    );
  }
}

class _Pad extends StatelessWidget {
  const _Pad({required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) {
    final list = ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: children);
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class _Overview extends ConsumerWidget {
  const _Overview();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gpa = ref.watch(gpaProvider);
    final program = ref.watch(programProvider);
    final tr = ref.watch(transcriptProvider).valueOrNull; // the student's uploaded transcript, if any
    final tc = tr == null ? null : calcCgpa(tr.entries);
    final officialGpa = gpa.valueOrNull?.gpa;
    final fromTranscript = officialGpa == null && tc != null && tc.earned > 0;
    return _Pad(
      onRefresh: () async {
        ref.invalidate(gpaProvider);
        ref.invalidate(transcriptProvider);
        await ref.read(gpaProvider.future);
      },
      children: [
        AsyncBody<GpaSummary>(
          value: gpa,
          onRetry: () => ref.invalidate(gpaProvider),
          builder: (g) {
            final cgpa = g.gpa ?? (fromTranscript ? tc.cgpa : null);
            final earned = fromTranscript ? tc.earned : g.earned;
            final scale = g.gpa != null ? g.scaleMax : (fromTranscript ? 4.0 : null);
            return Row(children: [
              Expanded(child: _Stat(label: 'Cumulative GPA', value: cgpa == null ? '—' : cgpa.toStringAsFixed(2), suffix: scale == null ? '' : '/ ${scale.toStringAsFixed(2)}')),
              const SizedBox(width: OmniSpace.gutter),
              Expanded(child: _Stat(label: 'Credits earned', value: earned.toStringAsFixed(earned % 1 == 0 ? 0 : 1))),
            ]);
          },
        ),
        const SizedBox(height: 8),
        Text(
          fromTranscript
              ? 'These numbers come from the transcript you uploaded (student-uploaded, not an official record). Open the CGPA tab for the full breakdown and simulators.'
              : 'Official results only — published by your university. Unpublished or provisional grades are never shown or estimated here.',
          style: const TextStyle(color: OmniColors.outline, fontSize: 12),
        ),
        const SectionHeader('Degree progress'),
        AsyncBody<Json?>(
          value: program,
          builder: (p) {
            if (p == null) {
              if (tr != null && tc != null) return _TranscriptSummary(tr: tr, tc: tc);
              return const EmptyState(title: 'No program on file', message: 'Your university has not linked a degree program to your membership. Upload your transcript in the CGPA tab to see your progress.', icon: Icons.school_outlined);
            }
            final total = (p['total_credits'] as num).toDouble();
            final earned = fromTranscript ? tc.earned : (gpa.valueOrNull?.earned ?? 0);
            return OmniCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['degree']} ${p['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: (earned / total).clamp(0, 1), minHeight: 6, backgroundColor: OmniColors.surfaceHigh, color: OmniColors.violet)),
                const SizedBox(height: 8),
                Text('${earned.toStringAsFixed(0)} of ${total.toStringAsFixed(0)} credits  ·  ${(total - earned).clamp(0, total).toStringAsFixed(0)} remaining', style: const TextStyle(fontFeatures: tabularFigures, color: OmniColors.onSurfaceVariant)),
                const SizedBox(height: 4),
                const Text('Requirement-level audit (major core, electives) needs degree-requirement data from your registrar.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
              ]),
            );
          },
        ),
      ],
    );
  }
}

/// Shown instead of "No program on file" when the student has uploaded a transcript.
class _TranscriptSummary extends StatelessWidget {
  const _TranscriptSummary({required this.tr, required this.tc});
  final StoredTranscript tr;
  final CgpaResult tc;
  @override
  Widget build(BuildContext context) {
    final sems = orderedSemesters(tr.entries);
    return OmniCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.major ?? 'Your program', style: const TextStyle(fontWeight: FontWeight.w600)),
        if ((tr.minor ?? '').isNotEmpty) Text('Minor: ${tr.minor}', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 12),
        Text('${tc.earned.toStringAsFixed(0)} credits earned  ·  ${sems.length} semesters  ·  ${tr.entries.length} course rows', style: const TextStyle(fontFeatures: tabularFigures, color: OmniColors.onSurfaceVariant)),
        const SizedBox(height: 4),
        const Text('Built from your uploaded transcript. No required-credit total is on file for this program yet, so there is no "remaining credits" bar.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.suffix = ''});
  final String label, value, suffix;
  @override
  Widget build(BuildContext context) => OmniCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 0.66, fontWeight: FontWeight.w700, color: OmniColors.outline)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5, fontFeatures: tabularFigures)),
            if (suffix.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6), child: Text(suffix, style: const TextStyle(color: OmniColors.outline))),
          ]),
        ]),
      );
}

class _Timetable extends ConsumerStatefulWidget {
  const _Timetable();
  @override
  ConsumerState<_Timetable> createState() => _TimetableState();
}

class _TimetableState extends ConsumerState<_Timetable> {
  bool _weekly = true;
  @override
  Widget build(BuildContext context) {
    final tt = ref.watch(timetableProvider);
    final term = ref.watch(currentTermProvider).valueOrNull;
    return _Pad(onRefresh: () async => ref.refresh(timetableProvider.future), children: [
      Row(children: [
        Expanded(child: Text(term == null ? 'No current term configured' : term['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('Today')), ButtonSegment(value: true, label: Text('Week'))],
          selected: {_weekly},
          onSelectionChanged: (s) => setState(() => _weekly = s.first),
        ),
      ]),
      const SizedBox(height: 8),
      Align(alignment: Alignment.centerLeft, child: FilledButton.tonalIcon(onPressed: () => showAddClassSheet(context), icon: const Icon(Icons.add), label: const Text('Add my class'))),
      const SizedBox(height: 12),
      AsyncBody<List<ClassSlot>>(
        value: tt,
        onRetry: () => ref.invalidate(timetableProvider),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No scheduled classes',
        emptyMessage: 'Tap “Add my class” to build your own schedule. Classes your university publishes will also appear here.',
        builder: (all) {
          final days = _weekly ? [for (var d = 1; d <= 7; d++) d] : [DateTime.now().weekday];
          final widgets = <Widget>[];
          for (final d in days) {
            final slots = all.where((c) => c.weekday == d).toList();
            if (slots.isEmpty && _weekly) continue;
            widgets.add(SectionHeader(weekdayNames[d - 1]));
            if (slots.isEmpty) widgets.add(const EmptyState(title: 'No classes today', icon: Icons.free_breakfast_outlined));
            for (final c in slots) {
              widgets.add(Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  accentBar: OmniColors.primaryContainer,
                  child: Row(children: [
                    SizedBox(width: 92, child: Text('${c.start}–${c.end}', style: const TextStyle(fontFeatures: tabularFigures, fontWeight: FontWeight.w600))),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c.courseCode} · ${c.courseTitle}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text([if (c.room != null) c.room!, if (c.iTeach) 'You teach this' else if (c.instructor != null) c.instructor!].join(' · '), style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                    ])),
                    if (c.isPersonal) IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => deletePersonalClass(ref, context, c.personalId!)),
                  ]),
                ),
              ));
            }
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
        },
      ),
      const SizedBox(height: 8),
      const Text('Times shown in your device time zone. Schedule changes published by your university appear here after the next refresh.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
    ]);
  }
}

class _Courses extends ConsumerWidget {
  const _Courses();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Pad(onRefresh: () async => ref.refresh(coursesProvider.future), children: [
        AsyncBody<List<Json>>(
          value: ref.watch(coursesProvider),
          onRetry: () => ref.invalidate(coursesProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No enrolled courses this term',
          builder: (rows) => Column(children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  child: Builder(builder: (_) {
                    final c = (r['course_sections'] as Json)['courses'] as Json;
                    return Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c['code'] as String, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.66, color: OmniColors.primary)),
                        Text(c['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (c['description'] != null) Text(c['description'] as String, style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                      ])),
                      Text('${c['credits']} cr', style: const TextStyle(fontFeatures: tabularFigures)),
                    ]);
                  }),
                ),
              ),
          ]),
        ),
      ]);
}

class _Assignments extends ConsumerStatefulWidget {
  const _Assignments();
  @override
  ConsumerState<_Assignments> createState() => _AssignmentsState();
}

class _AssignmentsState extends ConsumerState<_Assignments> {
  String _filter = 'all';
  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    return _Pad(onRefresh: () async => ref.refresh(assignmentsProvider.future), children: [
      Wrap(spacing: 8, children: [
        for (final f in const [('all', 'All'), ('assignment', 'Assignments'), ('quiz', 'Quizzes'), ('exam', 'Exams')])
          ChoiceChip(label: Text(f.$2), selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1)),
      ]),
      const SizedBox(height: 12),
      AsyncBody<List<AssignmentItem>>(
        value: ref.watch(assignmentsProvider),
        onRetry: () => ref.invalidate(assignmentsProvider),
        isEmpty: (d) => d.isEmpty,
        emptyTitle: 'No assignments or exams',
        builder: (all) {
          final shown = all.where((a) => _filter == 'all' || a.kind == _filter).toList();
          if (shown.isEmpty) return const EmptyState(title: 'Nothing in this category');
          final fmt = DateFormat('EEE d MMM, HH:mm');
          return Column(children: [
            for (final a in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  accentBar: a.isExam ? OmniColors.error : (a.due.isBefore(DateTime.now()) && !a.submitted ? OmniColors.warning : OmniColors.primaryContainer),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${a.courseCode} · due ${fmt.format(a.due)}${a.location != null ? ' · ${a.location}' : ''}', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                    ])),
                    if (a.submitted)
                      const StatusPill('Submitted')
                    else if (!a.isExam)
                      BusyButton(
                        label: 'Mark submitted',
                        outlined: true,
                        onPressed: () async {
                          try {
                            await ref.read(submissionRepoProvider).submit(tenant.universityId, a.id);
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        },
                      ),
                  ]),
                ),
              ),
          ]);
        },
      ),
      const SizedBox(height: 8),
      const Text('“Mark submitted” records that you submitted on the course platform; it does not upload work. Official deadlines come from your university.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
    ]);
  }
}

class _Results extends ConsumerWidget {
  const _Results();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Pad(onRefresh: () async => ref.refresh(resultsProvider.future), children: [
        AsyncBody<List<Json>>(
          value: ref.watch(resultsProvider),
          onRetry: () => ref.invalidate(resultsProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No published results yet',
          emptyMessage: 'Results appear here only after your university publishes them.',
          builder: (rows) {
            final byTerm = <String, List<Json>>{};
            for (final r in rows) {
              byTerm.putIfAbsent(r['term_name'] as String, () => []).add(r);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final e in byTerm.entries) ...[
                SectionHeader(e.key),
                for (final r in e.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: OmniCard(
                      child: Row(children: [
                        Expanded(child: Text('${r['course_code']} · ${r['course_title']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                        Text('${r['credits']} cr  ', style: const TextStyle(color: OmniColors.outline)),
                        StatusPill('${r['letter'] ?? '—'}', color: OmniColors.violet),
                      ]),
                    ),
                  ),
              ],
            ]);
          },
        ),
      ]);
}

class _Attendance extends ConsumerWidget {
  const _Attendance();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Pad(onRefresh: () async => ref.refresh(attendanceProvider.future), children: [
        const Text('Verified attendance records only (entered by instructors or imported by your university).', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
        const SizedBox(height: 12),
        AsyncBody<List<Json>>(
          value: ref.watch(attendanceProvider),
          onRetry: () => ref.invalidate(attendanceProvider),
          isEmpty: (d) => d.isEmpty,
          emptyTitle: 'No attendance records',
          emptyMessage: 'Attendance is shown only where your university provides verified data.',
          builder: (rows) => Column(children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OmniCard(
                  child: Builder(builder: (_) {
                    final attended = (r['attended'] as num).toInt();
                    final counted = (r['counted'] as num).toInt();
                    final pct = counted == 0 ? 0.0 : attended / counted;
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text('${r['course_code']} · ${r['course_title']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                        Text('${(pct * 100).round()}%', style: const TextStyle(fontFeatures: tabularFigures, fontWeight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 8),
                      ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: pct, minHeight: 6, backgroundColor: OmniColors.surfaceHigh, color: pct >= 0.75 ? OmniColors.tertiary : OmniColors.warning)),
                      const SizedBox(height: 4),
                      Text('$attended of $counted sessions attended', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 12)),
                    ]);
                  }),
                ),
              ),
          ]),
        ),
      ]);
}