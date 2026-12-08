import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/data/providers.dart';
import '../universities/tenant.dart';

String hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;
const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

class ClassSlot {
  ClassSlot(this.j);
  final Json j;
  String get courseCode => j['course_code'] as String;
  String get courseTitle => j['course_title'] as String;
  int get weekday => j['weekday'] as int;
  String get start => hm(j['starts_at'] as String);
  String get end => hm(j['ends_at'] as String);
  String? get room => j['room'] as String?;
  String? get instructor => j['instructor_name'] as String?;
  bool get iTeach => j['my_role'] == 'instructor';
  String? get personalId => j['personal_id'] as String?; // set only for classes the student added themselves
  bool get isPersonal => personalId != null;
}

/// A row of `personal_classes` reshaped like an official timetable row so every screen can show it.
ClassSlot personalSlot(Json r) => ClassSlot({
      ...r,
      'course_code': r['code'],
      'course_title': ((r['title'] as String?) ?? '').isEmpty ? 'My class' : r['title'],
      'instructor_name': r['instructor'],
      'personal_id': r['id'],
    });

class AssignmentItem {
  AssignmentItem(this.j);
  final Json j;
  String get id => j['id'] as String;
  String get title => j['title'] as String;
  String get kind => j['kind'] as String;
  String get courseCode => j['course_code'] as String;
  DateTime get due => DateTime.parse(j['due_at'] as String).toLocal();
  bool get submitted => j['submitted'] == true;
  String? get location => j['location'] as String?;
  bool get isExam => kind == 'exam';
}

class GpaSummary {
  GpaSummary({this.gpa, required this.attempted, required this.earned, this.scaleMax});
  final double? gpa;
  final double attempted, earned;
  final double? scaleMax;
  factory GpaSummary.fromJson(Json j) => GpaSummary(
        gpa: (j['gpa'] as num?)?.toDouble(),
        attempted: (j['credits_attempted'] as num?)?.toDouble() ?? 0,
        earned: (j['credits_earned'] as num?)?.toDouble() ?? 0,
        scaleMax: (j['scale_max'] as num?)?.toDouble(),
      );
}

final currentTermProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final t = ref.watch(tenantProvider);
  return ref.watch(supabaseProvider).from('academic_terms').select('id,name,starts_on,ends_on').eq('university_id', t.universityId).eq('is_current', true).maybeSingle();
});

final timetableProvider = FutureProvider.autoDispose<List<ClassSlot>>((ref) async {
  final t = ref.watch(tenantProvider);
  final sb = ref.watch(supabaseProvider);
  final term = await ref.watch(currentTermProvider.future);
  // Official timetable (needs a current term + published sections). IUB has none yet, so this is usually empty.
  final official = term == null
      ? <ClassSlot>[]
      : asRows(await sb.from('my_timetable').select().eq('university_id', t.universityId).eq('term_id', term['id']).order('weekday').order('starts_at'))
          .map(ClassSlot.new)
          .toList();
  // The student's own classes (recurring every week).
  final mine = asRows(await sb.from('personal_classes').select().eq('university_id', t.universityId)).map(personalSlot).toList();
  final all = [...official, ...mine];
  all.sort((a, b) {
    final d = a.weekday.compareTo(b.weekday);
    return d != 0 ? d : (a.j['starts_at'] as String).compareTo(b.j['starts_at'] as String);
  });
  return all;
});

final todayClassesProvider = Provider.autoDispose<AsyncValue<List<ClassSlot>>>((ref) {
  final today = DateTime.now().weekday;
  return ref.watch(timetableProvider).whenData((l) => l.where((c) => c.weekday == today).toList());
});

final assignmentsProvider = FutureProvider.autoDispose<List<AssignmentItem>>((ref) async {
  final t = ref.watch(tenantProvider);
  final rows = await ref.watch(supabaseProvider).from('my_assignments').select().eq('university_id', t.universityId).order('due_at');
  return asRows(rows).map(AssignmentItem.new).toList();
});

final gpaProvider = FutureProvider.autoDispose<GpaSummary>((ref) async {
  final t = ref.watch(tenantProvider);
  final data = await ref.watch(supabaseProvider).rpc('student_gpa', params: {'p_university': t.universityId});
  final rows = asRows(data);
  return rows.isEmpty ? GpaSummary(attempted: 0, earned: 0) : GpaSummary.fromJson(rows.first);
});

final resultsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final rows = await ref.watch(supabaseProvider).from('my_results').select().eq('university_id', t.universityId).order('term_name');
  return asRows(rows);
});

final attendanceProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final rows = await ref.watch(supabaseProvider).from('my_attendance').select().eq('university_id', t.universityId).order('course_code');
  return asRows(rows);
});

final coursesProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final t = ref.watch(tenantProvider);
  final term = await ref.watch(currentTermProvider.future);
  if (term == null) return [];
  final rows = await ref
      .watch(supabaseProvider)
      .from('student_enrollments')
      .select('id,status,course_sections!inner(id,term_id,syllabus_url,courses(code,title,credits,description))')
      .eq('university_id', t.universityId)
      .eq('status', 'enrolled')
      .eq('course_sections.term_id', term['id']);
  return asRows(rows);
});

final programProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final t = ref.watch(tenantProvider);
  final pid = t.membership.programId;
  if (pid == null) return null;
  return ref.watch(supabaseProvider).from('programs').select('name,degree,total_credits').eq('id', pid).maybeSingle();
});

class SubmissionRepo {
  SubmissionRepo(this.ref);
  final Ref ref;
  Future<void> submit(String universityId, String assignmentId) async {
    final sb = ref.read(supabaseProvider);
    await sb.from('assignment_submissions').insert({'university_id': universityId, 'assignment_id': assignmentId, 'student_id': sb.auth.currentUser!.id});
    ref.invalidate(assignmentsProvider);
  }
}

final submissionRepoProvider = Provider((ref) => SubmissionRepo(ref));
