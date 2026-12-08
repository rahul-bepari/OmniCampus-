import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/providers.dart';
import '../../core/errors/app_exception.dart';
import '../universities/tenant.dart';
import 'transcript_models.dart';

/// A transcript the student already saved. Student-uploaded data, never an official record.
class StoredTranscript {
  StoredTranscript({required this.meta, required this.entries});
  final Json meta;
  final List<TranscriptEntry> entries;
  String get verification => meta['verification'] as String;
  String get studentNumber => meta['student_number'] as String;
  String? get name => meta['name_on_transcript'] as String?;
  String? get major => meta['major'] as String?;
  String? get minor => meta['minor'] as String?;
  double? get reportedAttempted => (meta['reported_credits_attempted'] as num?)?.toDouble();
  DateTime get importedAt => DateTime.parse(meta['imported_at'] as String).toLocal();
  double? get reportedCgpa => (meta['reported_cgpa'] as num?)?.toDouble();
}

final transcriptProvider = FutureProvider.autoDispose<StoredTranscript?>((ref) async {
  final t = ref.watch(tenantProvider);
  final sb = ref.watch(supabaseProvider);
  final meta = await sb.from('transcript_imports').select().eq('university_id', t.universityId).maybeSingle();
  if (meta == null) return null;
  final rows = await sb.from('transcript_entries').select().eq('import_id', meta['id']).order('position');
  return StoredTranscript(meta: meta, entries: asRows(rows).map(TranscriptEntry.fromJson).toList());
});

class TranscriptRepo {
  TranscriptRepo(this.ref);
  final Ref ref;

  /// Sends ONLY the parsed rows; the PDF never leaves the device.
  Future<Json> save(String universityId, ParsedTranscript p) async {
    try {
      final res = await ref.read(supabaseProvider).rpc('import_transcript', params: {
        'p_university': universityId,
        'p_payload': {
          'student_number': p.studentId,
          'student_name': p.studentName,
          'major': p.major,
          'minor': p.minor,
          'cgpa': p.cgpa,
          'total_credits_earned': p.totalCreditsEarned,
          'total_credits_attempted': p.totalCreditsAttempted,
          'total_grade_points': p.totalGradePoints,
          'courses': [for (final c in p.courses) c.toJson()],
        },
      });
      ref.invalidate(transcriptProvider);
      return (res as Map).cast<String, dynamic>();
    } on PostgrestException catch (e) {
      // import_transcript raises deliberate, user-safe messages (wrong ID, ID already linked, ...).
      final msg = e.message.startsWith('transcript data failed validation')
          ? 'Some rows in this transcript could not be accepted. Please upload the original, unedited PDF from the IUB student portal.'
          : e.message;
      throw AppException(msg, retryable: false, code: e.code);
    }
  }

  Future<void> deleteMine(String universityId) async {
    await ref.read(supabaseProvider).rpc('delete_my_transcript', params: {'p_university': universityId});
    ref.invalidate(transcriptProvider);
  }
}

final transcriptRepoProvider = Provider((ref) => TranscriptRepo(ref));
