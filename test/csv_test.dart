import 'package:flutter_test/flutter_test.dart';
import 'package:omnicampus/core/utils/csv.dart';

void main() {
  test('parses header-keyed rows', () {
    final r = parseCsv('code,name\nCS,Computer Science\nMATH,Mathematics\n');
    expect(r.length, 2);
    expect(r.first, {'code': 'CS', 'name': 'Computer Science'});
  });
  test('handles quotes, commas, escaped quotes and CRLF', () {
    final r = parseCsv('code,title\r\n"CS 1","Intro, ""Basics"""\r\n');
    expect(r.single['title'], 'Intro, "Basics"');
  });
  test('ignores blank lines and normalises header case', () {
    final r = parseCsv('Code,Name\n\nCS,X\n');
    expect(r.single.keys, ['code', 'name']);
  });
  test('empty input yields no rows', () => expect(parseCsv(''), isEmpty));
}
