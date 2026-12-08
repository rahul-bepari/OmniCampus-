import 'transcript_models.dart';

/// Faithful Dart port of `parseIUBTranscript` from the iub-cgpa-calculator project.
/// Input is the plain text of the transcript, one visual line per '\n'.
/// Rules are intentionally identical to the web version (see test/transcript_parser_test.dart).
ParsedTranscript parseIubTranscript(String text) {
  final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  final courses = <TranscriptEntry>[];
  var currentSemester = '';
  final semesters = <String>[];

  String firstGroup(RegExp re) => re.firstMatch(text)?.group(1)?.trim() ?? '';
  double num0(String s) => double.tryParse(s) ?? 0;

  // "Name: TEST STUDENT Major(s): Computer Science" is ONE row, so stop the name before "Major(s):".
  final studentName = firstGroup(RegExp(r'Name:\s*(.+?)(?=\s+Major\(s\):|\s*$)', multiLine: true));
  final studentId = firstGroup(RegExp(r'ID:\s*(\d+)'));
  final major = firstGroup(RegExp(r'Major\(s\):\s*([^\n]+)'));
  var minor = firstGroup(RegExp(r'Minor:\s*([^\n]+)'));
  if (RegExp(r'^(none|n/a|-)$', caseSensitive: false).hasMatch(minor)) minor = '';
  final cgpa = num0(firstGroup(RegExp(r'Cumulative GPA\s*:\s*([\d.]+)')));
  final totalEarned = num0(firstGroup(RegExp(r'Total Credits Earned\s*:\s*([\d.]+)')));
  final totalAttempted = num0(firstGroup(RegExp(r'Total Credits Attempted\s*:\s*([\d.]+)')));
  final totalGp = num0(firstGroup(RegExp(r'Total Grade Point\s*:\s*([\d.]+)')));

  final semesterPattern = RegExp(r'^(SPRING|SUMMER[\s\d]*|AUTUMN)\s+\d{4}$', caseSensitive: false);
  final gradePattern = RegExp(r'^(A-?|B[+-]?|C[+-]?|D[+-]?|F|W|I)$');
  final typePattern = RegExp(r'^(T|R)$');
  final codePattern = RegExp(r'^[A-Z]{2,6}\d{3}L?$');
  final numPattern = RegExp(r'^\d+\.?\d*$');
  final ws = RegExp(r'\s+');
  final noise = RegExp(r'^(Course\s+Course|Semester|GPA|Total|Cumulative|Page|Advisor|ID:|Name:|Address|Minor)', caseSensitive: false);
  final hasDigit = RegExp(r'\d');
  var lastCourse = -1; // index of the course whose title may still continue on the next row(s)
  var continuations = 0;

  for (final line in lines) {
    if (semesterPattern.hasMatch(line)) {
      currentSemester = line.trim();
      if (!semesters.contains(currentSemester)) semesters.add(currentSemester);
      lastCourse = -1;
      continue;
    }

    final parts = line.split(ws);

    // A wrapped title: a row of plain words (no digits) straight after a course row, e.g. "Engineering".
    if (lastCourse >= 0 && continuations < 2 && !noise.hasMatch(line) && !hasDigit.hasMatch(line) && parts.length <= 6) {
      final c = courses[lastCourse];
      courses[lastCourse] = TranscriptEntry(
        courseCode: c.courseCode, courseTitle: '${c.courseTitle} $line', courseType: c.courseType, grade: c.grade,
        credit: c.credit, creditEarned: c.creditEarned, gradePoint: c.gradePoint, semester: c.semester);
      continuations++;
      continue;
    }
    lastCourse = -1;

    if (parts.length < 6) continue;
    if (!codePattern.hasMatch(parts[0])) continue;

    final nums = <double>[];
    for (var j = parts.length - 1; j >= 0 && nums.length < 4; j--) {
      if (numPattern.hasMatch(parts[j])) {
        nums.insert(0, num0(parts[j]));
      } else {
        break;
      }
    }
    if (nums.length < 4) continue;

    final numStartIdx = parts.length - nums.length;
    final gradeIdx = numStartIdx - 1;
    final grade = gradeIdx >= 0 ? parts[gradeIdx] : '';
    if (!gradePattern.hasMatch(grade) && grade != 'W') continue;

    var courseType = 'regular';
    var titleEnd = gradeIdx;
    if (gradeIdx > 1 && typePattern.hasMatch(parts[gradeIdx - 1])) {
      courseType = parts[gradeIdx - 1] == 'R' ? 'retake' : 'transfer';
      titleEnd = gradeIdx - 1;
    }

    final title = parts.sublist(1, titleEnd < 1 ? 1 : titleEnd).join(' ');
    if (title.isEmpty || currentSemester.isEmpty) continue;

    courses.add(TranscriptEntry(
      courseCode: parts[0],
      courseTitle: title,
      courseType: courseType,
      grade: grade,
      credit: nums[0],
      creditEarned: nums[1],
      gradePoint: nums[3],
      semester: currentSemester,
    ));
    lastCourse = courses.length - 1;
    continuations = 0;
  }

  return ParsedTranscript(
    studentName: studentName,
    studentId: studentId,
    major: major,
    minor: minor,
    cgpa: cgpa,
    totalCreditsEarned: totalEarned,
    totalCreditsAttempted: totalAttempted,
    totalGradePoints: totalGp,
    semesters: semesters,
    courses: courses,
  );
}
