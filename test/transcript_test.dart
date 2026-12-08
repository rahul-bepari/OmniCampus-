import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnicampus/features/transcript/cgpa_engine.dart';
import 'package:omnicampus/features/transcript/text_rows.dart';
import 'package:omnicampus/features/transcript/transcript_models.dart';
import 'package:omnicampus/features/transcript/transcript_parser.dart';

// Line layout assumed by the web parser: CODE TITLE [T|R] GRADE credit earned x gradePoint
const _sample = '''
Independent University, Bangladesh
Name: Test Student
ID: 2012345
Major(s): Computer Science and Engineering
SPRING 2022
CSE101 Introduction to Computing A 3.00 3.00 4.00 12.00
CSE101L Introduction to Computing Lab A- 1.00 1.00 3.70 3.70
MAT110 Calculus F 3.00 0.00 0.00 0.00
Page 1 of 1
SUMMER 2022
MAT110 Calculus R B 3.00 3.00 3.00 9.00
ENG101 English Composition T B+ 3.00 3.00 3.30 9.90
PHY101 Physics W 3.00 0.00 0.00 0.00
AUTUMN 2022
BUS201 Short line
Cumulative GPA : 3.35
Total Credits Earned : 7.0
Total Credits Attempted : 13.0
Total Grade Point : 24.7
''';

TranscriptEntry e(String code, String grade, double cr, {String type = 'regular', String sem = 'SPRING 2022'}) {
  final gp = (gradePoints[grade] ?? 0) * cr;
  return TranscriptEntry(
    courseCode: code, courseTitle: code, courseType: type, grade: grade,
    credit: cr, creditEarned: (grade == 'F' || grade == 'W') ? 0 : cr, gradePoint: gp, semester: sem);
}

void main() {
  group('parser', () {
    final p = parseIubTranscript(_sample);
    test('header fields', () {
      expect(p.studentName, 'Test Student');
      expect(p.studentId, '2012345');
      expect(p.major, 'Computer Science and Engineering');
      expect(p.cgpa, 3.35);
      expect(p.totalCreditsEarned, 7.0);
      expect(p.totalCreditsAttempted, 13.0);
      expect(p.totalGradePoints, 24.7);
    });
    test('semesters and rows; junk and short lines ignored', () {
      expect(p.semesters, ['SPRING 2022', 'SUMMER 2022', 'AUTUMN 2022']);
      expect(p.courses.map((c) => c.courseCode).toList(), ['CSE101', 'CSE101L', 'MAT110', 'MAT110', 'ENG101', 'PHY101']);
    });
    test('types, grades, numbers', () {
      final retake = p.courses[3];
      expect(retake.courseType, 'retake');
      expect(retake.courseTitle, 'Calculus');
      expect(retake.grade, 'B');
      expect(retake.gradePoint, 9.0);
      expect(p.courses[4].courseType, 'transfer');
      expect(p.courses[5].grade, 'W');
      expect(p.courses[1].courseTitle, 'Introduction to Computing Lab');
    });
    test('non-transcript text yields no courses', () {
      expect(parseIubTranscript('hello\nworld').courses, isEmpty);
    });
  });

  group('cgpa engine', () {
    test('plain average weighted by credit', () {
      final r = calcCgpa([e('CSE101', 'A', 3), e('CSE102', 'B', 3)]);
      expect(r.cgpa, 3.5);
      expect(r.earned, 6);
      expect(r.attempted, 6);
    });
    test('F counts as attempted only; W ignored', () {
      final r = calcCgpa([e('CSE101', 'A', 3), e('MAT110', 'F', 3), e('PHY101', 'W', 3)]);
      expect(r.cgpa, 4.0);
      expect(r.earned, 3);
      expect(r.attempted, 6);
    });
    test('retake completely replaces the original (even a good original)', () {
      final r = calcCgpa([e('MAT110', 'A', 3), e('MAT110', 'C', 3, type: 'retake')]);
      expect(r.cgpa, 2.0);
    });
    test('transfer-only entries are ignored', () {
      expect(calcCgpa([e('ENG101', 'A', 3, type: 'transfer')]).cgpa, 0);
    });
    test('matches the full sample transcript', () {
      final p = parseIubTranscript(_sample);
      final r = calcCgpa(p.courses);
      // CSE101 12 + CSE101L 3.7 + MAT110 retake 9 = 24.7 points over 7 earned credits
      expect(r.points, 24.7);
      expect(r.earned, 7);
      expect(r.cgpa, closeTo(3.53, 0.001));
    });
    test('applyRetake improves CGPA and affects the theory+lab pair', () {
      final cs = [e('CSE101', 'C', 3), e('CSE101L', 'C', 1), e('CSE102', 'A', 3)];
      final before = calcCgpa(cs).cgpa;
      final after = calcCgpa(applyRetake(cs, 'CSE101', 'A')).cgpa;
      expect(after > before, isTrue);
      expect(after, 4.0);
    });
    test('previewAddCourse really changes the CGPA (the web preview never did)', () {
      final cs = [e('CSE101', 'A', 3)];
      expect(previewAddCourse(cs, grade: 'B', credit: 3), 3.5);
      expect(previewAddCourse(cs, grade: 'F', credit: 3), 4.0); // F earns nothing, CGPA divides by earned credits
      expect(previewAddCourse(cs, grade: 'C', credit: 3, hasLab: true, labCredit: 1), closeTo((12 + 6 + 2) / 7, 0.01));
    });
    test('recommendations rank by gain and skip transfers', () {
      final cs = [e('CSE101', 'A', 3), e('CSE102', 'C', 3), e('CSE103', 'B', 3), e('ENG101', 'D', 3, type: 'transfer')];
      final r = recommendations(cs);
      expect(r.first.base, 'CSE102');
      expect(r.map((x) => x.base).contains('ENG101'), isFalse);
      expect(r.first.gain > r.last.gain || r.length == 1, isTrue);
    });
    test('terms sort chronologically: Spring < Summer < Autumn within a year', () {
      final cs = [e('A101', 'A', 3, sem: 'AUTUMN 2022'), e('B101', 'A', 3, sem: 'SPRING 2023'), e('C101', 'A', 3, sem: 'SUMMER 2022'), e('D101', 'A', 3, sem: 'SPRING 2022')];
      expect(orderedSemesters(cs), ['SPRING 2022', 'SUMMER 2022', 'AUTUMN 2022', 'SPRING 2023']);
    });
    test('consistency check flags a CGPA that disagrees with the printed one', () {
      final p = parseIubTranscript(_sample);
      expect(consistencyWarnings(p), isNotEmpty); // printed 3.35 vs calculated 3.53 for this made-up sample
    });
  });


  // A real IUB "Advisor Copy" transcript, text rebuilt row by row, with name/ID/address replaced by dummies.
  group('real IUB transcript fixture', () {
    final text = File('test/fixtures/iub_transcript_sample.txt').readAsStringSync();
    final p = parseIubTranscript(text);
    final calc = calcCgpa(p.courses);

    test('header: name stops before Major(s); major and minor read', () {
      expect(p.studentName, 'TEST STUDENT');
      expect(p.studentId, '2012345');
      expect(p.major, 'Computer Science');
      expect(p.minor, 'Management Information Systems');
    });
    test('11 semesters incl. "SUMMER 1" terms, 53 course rows (none lost at the page break)', () {
      expect(p.semesters.length, 11);
      expect(p.semesters[1], 'SUMMER 1 2023');
      expect(p.courses.length, 53);
    });
    test('printed totals are read', () {
      expect(p.cgpa, 2.74);
      expect(p.totalCreditsEarned, 108.0);
      expect(p.totalCreditsAttempted, 133.0);
      expect(p.totalGradePoints, 296.10);
    });
    test('calculated CGPA, credits and grade points equal the printed ones', () {
      expect(calc.cgpa, 2.74);
      expect(calc.earned, 108.0);
      expect(calc.points, 296.10);
      expect(consistencyWarnings(p), isEmpty);
    });
    test('every semester GPA equals the printed "GPA :" line', () {
      final printed = [for (final l in text.split('\n')) if (RegExp(r'^GPA\s*:').hasMatch(l)) l.split(':').last.trim()];
      final sems = orderedSemesters(p.courses);
      expect(printed.length, sems.length);
      for (var i = 0; i < sems.length; i++) {
        expect(semesterGpaText(p.courses, sems[i]), printed[i]);
      }
    });
    test('wrapped course titles are rebuilt', () {
      final t = {for (final c in p.courses) c.courseCode: c.courseTitle};
      expect(t['MAT212'], 'Probability & Statistics for Science & Engineering');
      expect(t['CSE216'], 'Microprocessor Interfacing & Assembly Language');
    });
    test('T rows have a later retake; passing grades with 0 credit are not counted', () {
      final retaken = {for (final c in p.courses) if (c.courseType == 'retake') c.courseCode};
      for (final c in p.courses.where((c) => c.courseType == 'transfer')) {
        expect(retaken.contains(c.courseCode), isTrue);
      }
      final cse104 = p.courses.firstWhere((c) => c.courseCode == 'CSE104');
      expect(cse104.grade, 'C+');
      expect(cse104.creditEarned, 0.0);
    });
    test('simulations: retaking PHY101 (D) with an A raises CGPA to 2.84', () {
      expect(calcCgpa(applyRetake(p.courses, 'PHY101', 'A')).cgpa, 2.84);
      expect(recommendations(p.courses).first.base, 'PHY101');
    });
  });

  group('terms and rounding', () {
    test('Summer 1 / Summer 2 sort between Spring and Autumn', () {
      final cs = [e('A101', 'A', 3, sem: 'AUTUMN 2023'), e('B101', 'A', 3, sem: 'SUMMER 2 2023'), e('C101', 'A', 3, sem: 'SUMMER 1 2023'), e('D101', 'A', 3, sem: 'SPRING 2023')];
      expect(orderedSemesters(cs), ['SPRING 2023', 'SUMMER 1 2023', 'SUMMER 2 2023', 'AUTUMN 2023']);
    });
    test('semester GPA ties round half to even like the transcript (2.225 -> 2.22)', () {
      final cs = [e('A101', 'B+', 3, sem: 'X 2026'), e('B101', 'C', 3, sem: 'X 2026'), e('C101', 'C+', 3, sem: 'X 2026'), e('D101', 'D+', 3, sem: 'X 2026')];
      expect(semesterGpaText(cs, 'X 2026'), '2.22');
    });
  });

  group('row builder', () {
    test('rebuilds lines from shuffled, slightly jittered words', () {
      final w = [
        const PositionedWord('A', left: 300, top: 100.4, height: 9),
        const PositionedWord('CSE101', left: 10, top: 100, height: 9),
        const PositionedWord('Intro', left: 80, top: 99.8, height: 9),
        const PositionedWord('SPRING', left: 10, top: 60, height: 9),
        const PositionedWord('2022', left: 70, top: 60.3, height: 9),
        const PositionedWord('3.00', left: 340, top: 100.1, height: 9),
      ]..shuffle();
      expect(wordsToRows(w), 'SPRING 2022\nCSE101 Intro A 3.00\n');
    });
    test('a wrapped title stays on its own row (real PDF geometry: rows 12pt apart, wrap 8pt below)', () {
      final w = [
        const PositionedWord('MAT212', left: 33, top: 574.7, height: 8),
        const PositionedWord('Science', left: 191.5, top: 574.7, height: 8),
        const PositionedWord('&', left: 218.4, top: 574.7, height: 8),
        const PositionedWord('A', left: 302.6, top: 574.7, height: 8),
        const PositionedWord('12.00', left: 530.8, top: 574.7, height: 8),
        const PositionedWord('Engineering', left: 103.5, top: 582.7, height: 8),
        const PositionedWord('CSE203', left: 33, top: 594.7, height: 8),
      ];
      expect(wordsToRows(w), 'MAT212 Science & A 12.00\nEngineering\nCSE203\n');
    });
    test('empty input', () => expect(wordsToRows(const []), ''));
  });
}
