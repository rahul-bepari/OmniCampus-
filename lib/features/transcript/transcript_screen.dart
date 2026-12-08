import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme/theme.dart';
import '../../app/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';
import 'cgpa_engine.dart';
import 'pdf_text_extractor.dart';
import 'transcript_models.dart';
import 'transcript_parser.dart';
import 'transcript_repository.dart';

/// Only IUB transcripts have a parser so far. Other universities see an honest "not available" card.
bool supportsTranscriptImport(TenantContext t) => t.university.slug == 'iub';

Color _gradeColor(String g) {
  if (g == 'A' || g == 'A-') return OmniColors.tertiary;
  if (g.startsWith('B')) return OmniColors.primary;
  if (g.startsWith('C')) return OmniColors.warning;
  if (g.startsWith('D')) return const Color(0xFFFB923C);
  if (g == 'F') return OmniColors.error;
  return OmniColors.outline;
}

String _signed(double v) => v >= 0 ? '+${v.toStringAsFixed(2)}' : v.toStringAsFixed(2);
String _credits(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

/// Dashboard nudge: shown only to IUB students who have not imported a transcript yet.
class TranscriptPromptCard extends ConsumerWidget {
  const TranscriptPromptCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(tenantProvider);
    if (!supportsTranscriptImport(tenant) || !tenant.isStudent) return const SizedBox.shrink();
    final st = ref.watch(transcriptProvider);
    if (st.valueOrNull != null || st.isLoading || st.hasError) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: OmniSpace.md),
      child: OmniCard(
        accentBar: OmniColors.tertiary,
        onTap: () => context.go('/academics?tab=cgpa'),
        child: Row(children: [
          const Icon(Icons.upload_file, color: OmniColors.tertiary),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Import your IUB transcript', style: TextStyle(fontWeight: FontWeight.w600)),
              SizedBox(height: 2),
              Text('Upload the PDF from the student portal to get your CGPA, retake planner and academic profile in seconds.',
                  style: TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
            ]),
          ),
          const Icon(Icons.chevron_right, color: OmniColors.outline),
        ]),
      ),
    );
  }
}

enum _View { semesters, simulate, plan }

class CgpaTab extends ConsumerStatefulWidget {
  const CgpaTab({super.key});
  @override
  ConsumerState<CgpaTab> createState() => _CgpaTabState();
}

class _CgpaTabState extends ConsumerState<CgpaTab> {
  _View _view = _View.semesters;
  String? _retakeBase;
  String _retakeGrade = 'A';
  String _newGrade = 'A';
  double _newCredit = 3;
  bool _hasLab = false;
  double _labCredit = 1;

  Future<void> _pickAndParse() async {
    final tenant = ref.read(tenantProvider);
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], withData: true);
    if (picked == null || picked.files.isEmpty) return;
    final bytes = picked.files.single.bytes;
    if (!mounted) return;
    if (bytes == null) return showInfo(context, 'Could not open that file. Please try again.');
    if (bytes.length > 8 * 1024 * 1024) return showInfo(context, 'That file is too large for a transcript (limit 8 MB).');

    final ParsedTranscript parsed;
    try {
      parsed = parseIubTranscript(extractPdfText(bytes));
    } on PdfReadException catch (e) {
      return showInfo(context, e.message);
    }
    if (parsed.courses.isEmpty) {
      return showInfo(context, 'No courses found. Please upload the original IUB transcript PDF (not a screenshot or a scan).');
    }
    if (parsed.studentId.isEmpty) {
      return showInfo(context, 'Could not find a student ID on this transcript.');
    }
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReviewSheet(
        parsed: parsed,
        onSave: () => ref.read(transcriptRepoProvider).save(tenant.universityId, parsed),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _retakeBase = null;
        _view = _View.semesters;
      });
      showInfo(context, 'Transcript saved to your account.');
    }
  }

  Future<void> _confirmDelete() async {
    final tenant = ref.read(tenantProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete transcript data?'),
        content: const Text('This removes your imported courses and grades from OmniCampus. You can upload your transcript again at any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(transcriptRepoProvider).deleteMine(tenant.universityId);
      if (mounted) showInfo(context, 'Transcript data deleted.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(tenantProvider);
    if (!supportsTranscriptImport(tenant)) {
      return ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: const [
        UnavailableCard(
          title: 'Transcript import',
          requirement: 'Transcript reading is available for Independent University, Bangladesh (IUB) only. Other universities need their own transcript format added.',
          icon: Icons.upload_file,
        ),
      ]);
    }
    final st = ref.watch(transcriptProvider);
    return RefreshIndicator(
      onRefresh: () async => ref.refresh(transcriptProvider.future),
      child: ListView(padding: const EdgeInsets.all(OmniSpace.margin), children: [
        AsyncBody<StoredTranscript?>(
          value: st,
          onRetry: () => ref.invalidate(transcriptProvider),
          builder: (t) => t == null ? _Intro(onPick: _pickAndParse) : _loaded(t),
        ),
      ]),
    );
  }

  Widget _loaded(StoredTranscript t) {
    final entries = t.entries;
    final result = calcCgpa(entries);
    final cgpaColor = result.cgpa >= 3.5 ? OmniColors.tertiary : result.cgpa >= 3.0 ? OmniColors.primary : result.cgpa >= 2.5 ? OmniColors.warning : OmniColors.error;
    final reported = t.reportedCgpa ?? 0;
    final mismatch = reported > 0 && (reported - result.cgpa).abs() > 0.011;
    final verified = t.verification != 'self_reported';

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: _Stat(label: 'Cumulative GPA', value: result.cgpa.toStringAsFixed(2), suffix: '/ 4.00', color: cgpaColor)),
        const SizedBox(width: OmniSpace.gutter),
        Expanded(child: _Stat(label: 'Credits earned', value: _credits(result.earned), suffix: 'of ${_credits(t.reportedAttempted ?? result.attempted)}')),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        StatusPill(verified ? 'ID matches your university email' : 'Student-uploaded · unverified', color: verified ? OmniColors.tertiary : OmniColors.warning),
        Text('ID ${t.studentNumber}${t.major == null ? '' : ' · ${t.major}'}${(t.minor ?? '').isEmpty ? '' : ' (minor: ${t.minor})'} · imported ${DateFormat('d MMM yyyy').format(t.importedAt)}',
            style: const TextStyle(color: OmniColors.outline, fontSize: 12)),
      ]),
      if (mismatch) ...[
        const SizedBox(height: 8),
        Text('Heads up: your transcript prints a CGPA of ${reported.toStringAsFixed(2)}, while the IUB rules (retakes replace old grades, W ignored) give ${result.cgpa.toStringAsFixed(2)}. Your portal is the official number.',
            style: const TextStyle(color: OmniColors.warning, fontSize: 12)),
      ],
      const SizedBox(height: OmniSpace.md),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<_View>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _View.semesters, label: Text('Semesters')),
            ButtonSegment(value: _View.simulate, label: Text('Simulate')),
            ButtonSegment(value: _View.plan, label: Text('Improve')),
          ],
          selected: {_view},
          onSelectionChanged: (s) => setState(() => _view = s.first),
        ),
      ),
      const SizedBox(height: OmniSpace.md),
      switch (_view) {
        _View.semesters => _semesters(entries),
        _View.simulate => _simulate(entries, result),
        _View.plan => _plan(entries, result),
      },
      const SizedBox(height: OmniSpace.lg),
      Wrap(spacing: 8, runSpacing: 8, children: [
        BusyButton(label: 'Upload updated transcript', icon: Icons.upload_file, outlined: true, onPressed: _pickAndParse),
        TextButton.icon(onPressed: _confirmDelete, icon: const Icon(Icons.delete_outline), label: const Text('Delete my transcript data')),
      ]),
      const SizedBox(height: 8),
      const Text('Imported from a PDF you provided; OmniCampus cannot confirm it matches your official record. Simulations are never saved.',
          style: TextStyle(color: OmniColors.outline, fontSize: 12)),
    ]);
  }

  /// Small label after the credit count. On the IUB transcript "T" marks an attempt that a later retake replaced,
  /// and some passing grades earn no credit (they are not counted towards the CGPA).
  String _chipNote(TranscriptEntry c, Set<String> retaken) {
    if (c.courseType == 'retake') return ' · retake';
    if (c.courseType == 'transfer') return retaken.contains(c.courseCode) ? ' · replaced by retake' : ' · T';
    if (c.creditEarned == 0 && c.grade != 'F' && c.grade != 'W' && c.grade != 'I') return ' · not counted';
    return '';
  }

  Widget _semesters(List<TranscriptEntry> entries) {
    final retaken = {for (final c in entries) if (c.courseType == 'retake') c.courseCode};
    return Column(children: [
      for (final sem in orderedSemesters(entries))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OmniCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(sem, style: const TextStyle(fontWeight: FontWeight.w700))),
                Builder(builder: (_) {
                  final g = semesterGpa(entries, sem);
                  return StatusPill('GPA ${semesterGpaText(entries, sem)}', color: g == null ? OmniColors.outline : _gradeColor(g >= 3.7 ? 'A' : g >= 3.0 ? 'B' : g >= 2.0 ? 'C' : 'D'));
                }),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in entries.where((c) => c.semester == sem))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(color: OmniColors.surfaceHigh, borderRadius: BorderRadius.circular(OmniRadius.base)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(c.courseCode, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                      const SizedBox(width: 6),
                      Text(c.grade, style: TextStyle(color: _gradeColor(c.grade), fontWeight: FontWeight.w700, fontSize: 12)),
                      const SizedBox(width: 6),
                      Text('${_credits(c.credit)}cr${_chipNote(c, retaken)}',
                          style: const TextStyle(color: OmniColors.outline, fontSize: 11)),
                    ]),
                  ),
              ]),
            ]),
          ),
        ),
    ]);
  }

  Widget _dd<T>(String label, T value, List<T> items, String Function(T) text, ValueChanged<T?> onChanged) => InputDecorator(
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            items: [for (final i in items) DropdownMenuItem<T>(value: i, child: Text(text(i)))],
            onChanged: onChanged,
          ),
        ),
      );

  Widget _delta(String title, double before, double after) {
    final d = round2(after - before);
    final color = d > 0 ? OmniColors.tertiary : d < 0 ? OmniColors.error : OmniColors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text('$title  ', style: const TextStyle(color: OmniColors.onSurfaceVariant)),
        Text(before.toStringAsFixed(2), style: const TextStyle(fontFeatures: tabularFigures)),
        const Text('  →  '),
        Text(after.toStringAsFixed(2), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: color, fontFeatures: tabularFigures)),
        const SizedBox(width: 8),
        Text(_signed(d), style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _simulate(List<TranscriptEntry> entries, CgpaResult current) {
    final options = retakeOptions(entries);
    final bases = [for (final o in options) baseCode(o.courseCode)];
    final base = bases.contains(_retakeBase) ? _retakeBase : null;
    double? retakeCgpa;
    if (base != null) retakeCgpa = calcCgpa(applyRetake(entries, base, _retakeGrade)).cgpa;
    final addCgpa = previewAddCourse(entries, grade: _newGrade, credit: _newCredit, hasLab: _hasLab, labCredit: _labCredit);

    return Column(children: [
      OmniCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('If I retake a course…', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('At IUB a retake replaces the old grade (theory and lab together).', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Course', border: OutlineInputBorder(), isDense: true),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: base,
                isExpanded: true,
                isDense: true,
                hint: const Text('Choose a course'),
                items: [
                  for (final o in options)
                    DropdownMenuItem<String>(value: baseCode(o.courseCode), child: Text('${baseCode(o.courseCode)} · ${o.courseTitle} (${o.grade})', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _retakeBase = v),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _dd<String>('New grade', _retakeGrade, selectableGrades, (g) => g, (v) => setState(() => _retakeGrade = v ?? 'A')),
          if (retakeCgpa != null) _delta('CGPA', current.cgpa, retakeCgpa),
        ]),
      ),
      const SizedBox(height: 8),
      OmniCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('If I take a new course…', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _dd<String>('Grade', _newGrade, selectableGrades, (g) => g, (v) => setState(() => _newGrade = v ?? 'A'))),
            const SizedBox(width: 12),
            Expanded(child: _dd<double>('Credits', _newCredit, const [1, 1.5, 2, 3, 4], (c) => _credits(c), (v) => setState(() => _newCredit = v ?? 3))),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Has a lab'),
            value: _hasLab,
            onChanged: (v) => setState(() => _hasLab = v),
          ),
          if (_hasLab) _dd<double>('Lab credits', _labCredit, const [0.5, 1, 1.5], (c) => _credits(c), (v) => setState(() => _labCredit = v ?? 1)),
          _delta('CGPA', current.cgpa, addCgpa),
        ]),
      ),
    ]);
  }

  Widget _plan(List<TranscriptEntry> entries, CgpaResult current) {
    final recs = recommendations(entries);
    if (recs.isEmpty) {
      return const EmptyState(title: 'Nothing to improve', message: 'Every graded course is already an A or A-.', icon: Icons.emoji_events_outlined);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Retakes that would raise your CGPA the most if you earned an A:', style: TextStyle(color: OmniColors.onSurfaceVariant)),
      const SizedBox(height: 8),
      for (final r in recs)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OmniCard(
            accentBar: OmniColors.tertiary,
            onTap: () => setState(() {
              _retakeBase = r.base;
              _retakeGrade = 'A';
              _view = _View.simulate;
            }),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${r.base}${r.lab != null ? ' + lab' : ''}  ·  ${(r.theory ?? r.lab)?.courseTitle ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('Currently ${r.worstGrade}  ·  CGPA ${current.cgpa.toStringAsFixed(2)} → ${r.potential.toStringAsFixed(2)}', style: const TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 13)),
                ]),
              ),
              StatusPill(_signed(r.gain), color: OmniColors.tertiary),
            ]),
          ),
        ),
    ]);
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.onPick});
  final Future<void> Function() onPick;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        OmniCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.upload_file, color: OmniColors.tertiary),
              SizedBox(width: 10),
              Expanded(child: Text('Import your IUB transcript', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18))),
            ]),
            const SizedBox(height: 10),
            const Text('Upload the transcript PDF from the IUB student portal. OmniCampus reads every course and grade and gives you your CGPA, semester GPAs, a retake simulator and improvement suggestions.',
                style: TextStyle(color: OmniColors.onSurfaceVariant)),
            const SizedBox(height: 14),
            const _Bullet('1.  Download your transcript (PDF) from the IUB student portal.'),
            const _Bullet('2.  Tap the button below and choose that PDF.'),
            const _Bullet('3.  Review what was found, then save.'),
            const SizedBox(height: 14),
            BusyButton(label: 'Choose transcript PDF', icon: Icons.upload_file, onPressed: onPick),
          ]),
        ),
        const SectionHeader('Your privacy'),
        const OmniCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Bullet('•  The PDF is read on your device and is never uploaded or stored.'),
            _Bullet('•  Only the extracted course list, your name and student ID are saved to your account.'),
            _Bullet('•  Only you can see it — not other students, and not university staff.'),
            _Bullet('•  You can delete it at any time.'),
            _Bullet('•  It is marked "student-uploaded", never treated as an official record.'),
          ]),
        ),
      ]);
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(text, style: const TextStyle(fontSize: 14)));
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.suffix = '', this.color});
  final String label, value, suffix;
  final Color? color;
  @override
  Widget build(BuildContext context) => OmniCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 0.66, fontWeight: FontWeight.w700, color: OmniColors.outline)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5, fontFeatures: tabularFigures, color: color)),
            if (suffix.isNotEmpty) Flexible(child: Padding(padding: const EdgeInsets.only(left: 6), child: Text(suffix, style: const TextStyle(color: OmniColors.outline, fontSize: 12), overflow: TextOverflow.ellipsis))),
          ]),
        ]),
      );
}

/// "Here is what we found — is it right?" before anything is saved.
class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet({required this.parsed, required this.onSave});
  final ParsedTranscript parsed;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    final calc = calcCgpa(parsed.courses);
    final warnings = consistencyWarnings(parsed);
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(k, style: const TextStyle(color: OmniColors.outline))),
            Expanded(child: Text(v.isEmpty ? '—' : v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(OmniSpace.margin, 0, OmniSpace.margin, MediaQuery.of(context).viewInsets.bottom + OmniSpace.margin),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Check what we found', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            row('Name', parsed.studentName),
            row('Student ID', parsed.studentId),
            row('Major', parsed.major),
            if (parsed.minor.isNotEmpty) row('Minor', parsed.minor),
            row('Semesters', '${parsed.semesters.length}'),
            row('Courses', '${parsed.courses.length}'),
            row('CGPA (calculated)', calc.cgpa.toStringAsFixed(2)),
            if (parsed.cgpa > 0) row('CGPA (on PDF)', parsed.cgpa.toStringAsFixed(2)),
            row('Credits earned', _credits(calc.earned)),
            if (warnings.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final w in warnings) Text('⚠ $w', style: const TextStyle(color: OmniColors.warning, fontSize: 13)),
              const Text('If the courses above look right you can still save; your portal remains the official source.', style: TextStyle(color: OmniColors.outline, fontSize: 12)),
            ],
            const SizedBox(height: 12),
            const Text('Saving stores the course list, name and student ID in your account (private to you). The PDF itself is not uploaded.',
                style: TextStyle(color: OmniColors.onSurfaceVariant, fontSize: 12)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel'))),
              const SizedBox(width: 12),
              Expanded(
                child: BusyButton(
                  label: 'Save to my account',
                  onPressed: () async {
                    try {
                      await onSave();
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
