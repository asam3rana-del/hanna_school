import 'package:flutter_test/flutter_test.dart';

import 'package:hanna_school/services/csv_io.dart';

void main() {
  test('csv parse: quotes, commas, newlines, BOM, CRLF', () {
    final r = Csv.parse('\uFEFFname,class,address\r\n"Ali, Raza",Class 5,"Line 1\nLine 2"\r\nSara,"Class ""3""",\r\n\r\n');
    expect(r.length, 3);
    expect(r[1], ['Ali, Raza', 'Class 5', 'Line 1\nLine 2']);
    expect(r[2], ['Sara', 'Class "3"', '']);
  });

  test('csv parse: semicolon (European Excel)', () {
    final r = Csv.parse('name;class\nAli;Class 1\n');
    expect(r[1], ['Ali', 'Class 1']);
  });

  test('csv encode round trip', () {
    final rows = [
      ['a', 'b,c', 'd"e', 'علی'],
      [1, 2.5, 3.0, null],
    ];
    final back = Csv.parse(Csv.encode(rows));
    expect(back[0], ['a', 'b,c', 'd"e', 'علی']);
    expect(back[1], ['1', '2.50', '3', '']);
  });

  test('import dates in common formats', () {
    expect(StudentImport.date('2025-04-01'), '2025-04-01');
    expect(StudentImport.date('01/04/2025'), '2025-04-01');
    expect(StudentImport.date('1-4-25'), '2025-04-01');
    expect(StudentImport.date('31.12.2024'), '2024-12-31');
    expect(StudentImport.date('13/13/2024'), isNull);
    expect(StudentImport.date('abc'), isNull);
  });
}
