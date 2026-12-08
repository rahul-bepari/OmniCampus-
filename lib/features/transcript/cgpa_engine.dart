import 'transcript_models.dart';

/// Dart port of the CGPA rules from the iub-cgpa-calculator project (app/dashboard/page.tsx).
/// IUB rules: W is ignored; F counts as attempted with 0 points; a retake (R) replaces the
/// original entry completely; a transfer (T) entry is ignored. Pure Dart, no Flutter.

const Map<String, double> gradePoints = {
  'A': 4.00, 'A-': 3.70, 'B+': 3.30, 'B': 3.00, 'B-': 2.70,
  'C+': 2.30, 'C': 2.00, 'C-': 1.70, 'D+': 1.30, 'D': 1.00, 'F': 0.00,
};
const List<String> selectableGrades = ['A', 'A-', 'B+', 'B', 'B-', 'C+', 'C', 'C-', 'D+', 'D', 'F'];
const List<String> lowGrades = ['F', 'D', 'D+', 'C-', 'C', 'C+', 'B-', 'B'];

/// JavaScript's Math.round (half rounds up) so results match the web calculator exactly.
double jsRound(double x) => (x + 0.5).floorToDouble();
double round2(double x) => jsRound(x * 100) / 100;

String baseCode(String code) => code.endsWith('L') ? code.substring(0, code.length - 1) : code;

class CgpaResult {
  const CgpaResult({required this.cgpa, required this.earned, required this.points, required this.attempted});
  final double cgpa, earned, points, attempted;
}

CgpaResult calcCgpa(List<TranscriptEntry> cs) {
  final grouped = <String, List<TranscriptEntry>>{};
  for (final c in cs) {
    grouped.putIfAbsent(c.courseCode, () => []).add(c);
  }

  var totalEarned = 0.0, totalPoints = 0.0, totalAttempted = 0.0;

  TranscriptEntry? firstWhere(List<TranscriptEntry> l, bool Function(TranscriptEntry) f) {
    for (final e in l) {
      if (f(e)) return e;
    }
    return null;
  }

  grouped.forEach((_, entries) {
    final retake = firstWhere(entries, (e) => e.courseType == 'retake');
    final regular = firstWhere(entries, (e) => e.courseType == 'regular' || e.courseType == 'new');
    if (retake != null) {
      if (retake.grade == 'W') return;
      totalEarned += retake.creditEarned;
      totalPoints += retake.gradePoint;
      totalAttempted += retake.credit;
    } else if (regular != null) {
      if (regular.grade == 'W') return;
      if (regular.grade == 'F') {
        totalAttempted += regular.credit;
        return;
      }
      totalEarned += regular.creditEarned;
      totalPoints += regular.gradePoint;
      totalAttempted += regular.credit;
    }
    // transfer-only: ignored
  });

  return CgpaResult(
    cgpa: totalEarned > 0 ? round2(totalPoints / totalEarned) : 0,
    earned: totalEarned,
    points: round2(totalPoints),
    attempted: totalAttempted,
  );
}

/// Semester GPA as shown on the web overview card: only entries with earned credit.
double? semesterGpa(List<TranscriptEntry> cs, String semester) {
  var gp = 0.0, earned = 0.0;
  for (final c in cs) {
    if (c.semester == semester && c.creditEarned > 0) {
      gp += c.gradePoint;
      earned += c.creditEarned;
    }
  }
  return earned > 0 ? gp / earned : null;
}

/// Sort key: year, then Spring < Summer 1 < Summer 2 < Autumn. IUB labels summer terms "SUMMER 1 2023".
/// Unknown labels sort last, keeping input order.
int termOrder(String label) {
  final year = int.tryParse(RegExp(r'(\d{4})\s*$').firstMatch(label)?.group(1) ?? '') ?? 9999;
  final l = label.toUpperCase();
  int season;
  if (l.startsWith('SPRING')) {
    season = 1;
  } else if (l.startsWith('SUMMER')) {
    season = RegExp(r'^SUMMER\s+2\b').hasMatch(l) ? 3 : 2;
  } else if (l.startsWith('AUTUMN')) {
    season = 4;
  } else {
    season = 5;
  }
  return year * 10 + season;
}

/// Semester GPA to 2 decimals using exact integer maths. On an exact tie it rounds half to even, which is what the
/// IUB transcript does (26.70 points / 12 credits = 2.225 is printed as 2.22; plain float rounding would show 2.23).
String semesterGpaText(List<TranscriptEntry> cs, String semester) {
  var pts = 0, earned = 0; // hundredths
  for (final c in cs) {
    if (c.semester == semester && c.creditEarned > 0) {
      pts += (c.gradePoint * 100).round();
      earned += (c.creditEarned * 100).round();
    }
  }
  if (earned == 0) return '—';
  final scaled = pts * 100;
  var q = scaled ~/ earned;
  final r = scaled % earned;
  if (2 * r > earned || (2 * r == earned && q.isOdd)) q++;
  return (q / 100).toStringAsFixed(2);
}

List<String> orderedSemesters(List<TranscriptEntry> cs) {
  final seen = <String>[];
  for (final c in cs) {
    if (!seen.contains(c.semester)) seen.add(c.semester);
  }
  final idx = {for (var i = 0; i < seen.length; i++) seen[i]: i};
  seen.sort((a, b) {
    final d = termOrder(a).compareTo(termOrder(b));
    return d != 0 ? d : idx[a]!.compareTo(idx[b]!);
  });
  return seen;
}

/// "What if I retake this course and get [newGrade]?" Applies to the theory+lab pair (same base code),
/// exactly like the web app: only entries that currently earned credit are replaced.
List<TranscriptEntry> applyRetake(List<TranscriptEntry> cs, String base, String newGrade) => [
      for (final x in cs)
        if (baseCode(x.courseCode) == base && x.creditEarned > 0)
          x.copyWith(grade: newGrade, gradePoint: (gradePoints[newGrade] ?? 0) * x.credit)
        else
          x
    ];

/// Courses a student could retake (one per theory/lab pair) that earned credit.
List<TranscriptEntry> retakeOptions(List<TranscriptEntry> cs) {
  final seen = <String>{};
  return [
    for (final c in cs)
      if (c.creditEarned > 0 && seen.add(baseCode(c.courseCode))) c
  ];
}

/// "What if I take a new course and get [grade]?" (optionally with a lab).
/// NOTE: the web version's preview omitted course_code/course_type, so its preview never changed.
/// This implementation gives the hypothetical rows real keys so the preview works.
double previewAddCourse(List<TranscriptEntry> cs, {required String grade, required double credit, bool hasLab = false, double labCredit = 1}) {
  final g = gradePoints[grade] ?? 0;
  TranscriptEntry row(String code, double cr) => TranscriptEntry(
        courseCode: code, courseTitle: 'What-if', courseType: 'new', grade: grade, credit: cr,
        creditEarned: grade == 'F' ? 0 : cr, gradePoint: g * cr, semester: 'What-if');
  return calcCgpa([...cs, row('WHATIF101', credit), if (hasLab) row('WHATIF101L', labCredit)]).cgpa;
}

class Recommendation {
  const Recommendation({required this.base, required this.theory, required this.lab, required this.worstGrade, required this.potential, required this.gain});
  final String base, worstGrade;
  final TranscriptEntry? theory, lab;
  final double potential, gain;
}

/// Top-5 retakes by CGPA gain if the pair were re-done with an A. Port of `getRecs`.
List<Recommendation> recommendations(List<TranscriptEntry> cs) {
  final cgpa = calcCgpa(cs).cgpa;
  final seen = <String>{};
  final recs = <Recommendation>[];

  TranscriptEntry? find(String code) {
    for (final c in cs) {
      if (c.courseCode == code && c.creditEarned > 0) return c;
    }
    return null;
  }

  for (final c in cs) {
    if (!((c.creditEarned > 0 || c.grade == 'F') && lowGrades.contains(c.grade) && c.courseType != 'transfer')) continue;
    final base = baseCode(c.courseCode);
    if (!seen.add(base)) continue;
    final theory = find(base), lab = find('${base}L');

    final updated = [
      for (final x in cs)
        if (baseCode(x.courseCode) == base && x.creditEarned > 0) x.copyWith(grade: 'A', gradePoint: 4.0 * x.credit) else x
    ];
    final newCgpa = calcCgpa(updated).cgpa;
    final gain = round2(newCgpa - cgpa);

    final pair = [theory?.grade, lab?.grade].whereType<String>().toList();
    var worst = pair.isEmpty ? 'F' : pair.first;
    for (final g in pair) {
      if ((gradePoints[g] ?? 0) < (gradePoints[worst] ?? 0)) worst = g;
    }
    recs.add(Recommendation(base: base, theory: theory, lab: lab, worstGrade: worst, potential: newCgpa, gain: gain));
  }
  // Dart's sort is not stable; mimic JS's stable sort by carrying the original index.
  final order = {for (var i = 0; i < recs.length; i++) recs[i]: i};
  recs.sort((a, b) {
    final d = b.gain.compareTo(a.gain);
    return d != 0 ? d : order[a]!.compareTo(order[b]!);
  });
  return recs.take(5).toList();
}

/// Cross-checks the transcript's own printed totals against our calculation.
/// Returns human-readable warnings (empty list = everything agrees).
List<String> consistencyWarnings(ParsedTranscript p) {
  final calc = calcCgpa(p.courses);
  final w = <String>[];
  if (p.cgpa > 0 && (calc.cgpa - p.cgpa).abs() > 0.011) {
    w.add('Calculated CGPA ${calc.cgpa.toStringAsFixed(2)} differs from the ${p.cgpa.toStringAsFixed(2)} printed on the transcript.');
  }
  if (p.totalCreditsEarned > 0 && (calc.earned - p.totalCreditsEarned).abs() > 0.01) {
    w.add('Calculated credits earned (${calc.earned}) differ from the transcript (${p.totalCreditsEarned}).');
  }
  return w;
}
