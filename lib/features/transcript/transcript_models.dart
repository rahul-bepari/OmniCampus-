/// Pure Dart (no Flutter imports) so it can be unit-tested anywhere.

/// One row of an IUB transcript.
/// `courseType` is one of: regular | retake | transfer | new
/// (`new` = added by the student in the what-if calculator, never from a transcript).
class TranscriptEntry {
  const TranscriptEntry({
    required this.courseCode,
    required this.courseTitle,
    required this.courseType,
    required this.grade,
    required this.credit,
    required this.creditEarned,
    required this.gradePoint,
    required this.semester,
  });

  final String courseCode, courseTitle, courseType, grade, semester;
  final double credit, creditEarned, gradePoint;

  TranscriptEntry copyWith({String? courseType, String? grade, double? gradePoint, double? creditEarned}) => TranscriptEntry(
        courseCode: courseCode,
        courseTitle: courseTitle,
        courseType: courseType ?? this.courseType,
        grade: grade ?? this.grade,
        credit: credit,
        creditEarned: creditEarned ?? this.creditEarned,
        gradePoint: gradePoint ?? this.gradePoint,
        semester: semester,
      );

  Map<String, dynamic> toJson() => {
        'course_code': courseCode,
        'course_title': courseTitle,
        'course_type': courseType,
        'grade': grade,
        'credit': credit,
        'credit_earned': creditEarned,
        'grade_point': gradePoint,
        'semester': semester,
      };

  /// Tolerant of numeric columns arriving as numbers or strings (PostgREST can send either).
  static double _d(Object? v) => v is num ? v.toDouble() : double.parse(v.toString());

  factory TranscriptEntry.fromJson(Map<String, dynamic> j) => TranscriptEntry(
        courseCode: j['course_code'] as String,
        courseTitle: j['course_title'] as String,
        courseType: j['course_type'] as String,
        grade: j['grade'] as String,
        credit: _d(j['credit']),
        creditEarned: _d(j['credit_earned']),
        gradePoint: _d(j['grade_point']),
        semester: j['semester'] as String,
      );
}

/// What the parser pulled out of the transcript PDF text.
class ParsedTranscript {
  const ParsedTranscript({
    required this.studentName,
    required this.studentId,
    required this.major,
    this.minor = '',
    required this.cgpa,
    required this.totalCreditsEarned,
    required this.totalCreditsAttempted,
    required this.totalGradePoints,
    required this.semesters,
    required this.courses,
  });

  final String studentName, studentId, major, minor;
  final double cgpa, totalCreditsEarned, totalCreditsAttempted, totalGradePoints;
  final List<String> semesters;
  final List<TranscriptEntry> courses;
}
