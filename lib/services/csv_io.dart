import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../db/gym_db.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/audit.dart';
import '../services/perm.dart';
import '../utils/fmt.dart';

/// CSV (Excel isay khol leta hai): parhna, likhna, share / save.
class Csv {
  Csv._();

  /// RFC-4180: "quoted, fields", "" = ", naye line quotes ke andar. ; ya tab bhi (Excel ke regional formats).
  static List<List<String>> parse(String text) {
    var t = text;
    if (t.startsWith('\uFEFF')) t = t.substring(1);
    final firstLine = t.split('\n').first;
    final sep = firstLine.split(',').length >= firstLine.split(';').length
        ? (firstLine.split(',').length >= firstLine.split('\t').length ? ',' : '\t')
        : (firstLine.split(';').length >= firstLine.split('\t').length ? ';' : '\t');
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < t.length; i++) {
      final c = t[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < t.length && t[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          cell.write(c);
        }
        continue;
      }
      if (c == '"') {
        quoted = true;
      } else if (c == sep) {
        row.add(cell.toString());
        cell.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < t.length && t[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        cell.write(c);
      }
    }
    row.add(cell.toString());
    if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
    return rows;
  }

  static String _cell(Object? v) {
    final s = v == null ? '' : (v is double ? (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)) : '$v');
    if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) return '"${s.replaceAll('"', '""')}"';
    return s;
  }

  /// UTF-8 BOM ke saath — Excel Urdu naam sahi dikhata hai.
  static String encode(List<List<Object?>> rows) => '\uFEFF${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';

  static bool get _desktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  /// PC: "Save as"; phone: share (WhatsApp, Drive, Email). Wapas: message.
  static Future<String> save(String fileName, List<List<Object?>> rows) async {
    final bytes = utf8.encode(encode(rows));
    if (_desktop) {
      final path = await FilePicker.platform.saveFile(dialogTitle: 'Save CSV', fileName: fileName);
      if (path == null || path.isEmpty) return 'Cancelled';
      await File(path).writeAsBytes(bytes, flush: true);
      return 'Saved: $path';
    }
    final dir = await getTemporaryDirectory();
    final f = File(p.join(dir.path, fileName));
    await f.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(f.path, mimeType: 'text/csv')], subject: fileName);
    return 'Ready to share';
  }

  /// CSV file chunein aur parhein (null = cancel).
  static Future<List<List<String>>?> pick() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt'], withData: true);
    final f = r?.files.single;
    if (f == null) return null;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    if (bytes == null) return null;
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      text = latin1.decode(bytes); // purana Excel (ANSI)
    }
    return parse(text);
  }
}

// =====================================================================================================
// Students import
// =====================================================================================================

/// Template ke column (Excel mein bharein, "CSV UTF-8" save karein).
const studentImportHeaders = [
  'name', 'father_name', 'class', 'section', 'roll_no', 'phone', 'phone2', 'gender', 'admission_no', 'admission_date',
  'dob', 'b_form', 'address', 'concession', 'transport_fee', 'family_code', 'previous_dues',
];

class ImportRow {
  final int line;
  final Student student;
  final String classLabel;
  final double previousDues;
  final List<String> errors;
  final List<String> warnings;
  ImportRow(this.line, this.student, this.classLabel, this.previousDues, this.errors, this.warnings);
  bool get ok => errors.isEmpty;
}

class ImportPlan {
  final List<ImportRow> rows;
  final List<String> newClasses; // jo classes maujood nahi (bana di jayengi)
  ImportPlan(this.rows, this.newClasses);
  int get okCount => rows.where((r) => r.ok).length;
  int get errorCount => rows.length - okCount;
}

class StudentImport {
  StudentImport._();

  static List<List<Object?>> template() => [
        studentImportHeaders,
        ['Ali Raza', 'Muhammad Akram', 'Class 5', 'A', '12', '03001234567', '', 'male', '', '2025-04-01', '2015-06-20', '', 'Main Bazar', '0', '1500', '', '4000'],
        ['Ayesha Bibi', 'Muhammad Akram', 'Class 3', '', '7', '03001234567', '', 'female', '', '', '', '', '', '500', '0', '', '0'],
      ];

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-./]+'), '');

  static const _aliases = <String, String>{
    'name': 'name', 'studentname': 'name', 'student': 'name', 'naam': 'name',
    'fathername': 'father_name', 'father': 'father_name', 'guardian': 'father_name', 'walid': 'father_name',
    'class': 'class', 'classname': 'class', 'grade': 'class',
    'section': 'section',
    'rollno': 'roll_no', 'roll': 'roll_no', 'rollnumber': 'roll_no',
    'phone': 'phone', 'mobile': 'phone', 'contact': 'phone', 'fatherphone': 'phone', 'whatsapp': 'phone',
    'phone2': 'phone2', 'otherphone': 'phone2', 'mobile2': 'phone2',
    'gender': 'gender', 'sex': 'gender',
    'admissionno': 'admission_no', 'admno': 'admission_no', 'regno': 'admission_no', 'grno': 'admission_no',
    'admissiondate': 'admission_date', 'doa': 'admission_date',
    'dob': 'dob', 'dateofbirth': 'dob', 'birthdate': 'dob',
    'bform': 'b_form', 'cnic': 'b_form',
    'address': 'address',
    'concession': 'concession', 'discount': 'concession',
    'transportfee': 'transport_fee', 'transport': 'transport_fee', 'vanfee': 'transport_fee',
    'familycode': 'family_code', 'family': 'family_code',
    'previousdues': 'previous_dues', 'dues': 'previous_dues', 'balance': 'previous_dues', 'arrears': 'previous_dues', 'baqaya': 'previous_dues',
  };

  /// 2025-04-01, 01/04/2025, 1-4-2025, 01.04.2025 => yyyy-MM-dd (null = ghalat).
  static String? date(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    final iso = Fmt.parseYmd(t);
    if (iso != null && RegExp(r'^\d{4}-\d{1,2}-\d{1,2}$').hasMatch(t)) return Fmt.ymd(iso);
    final m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$').firstMatch(t);
    if (m == null) return null;
    var y = int.parse(m.group(3)!);
    if (y < 100) y += 2000;
    final d = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return Fmt.ymd(DateTime.utc(y, mo, d));
  }

  static double _num(String s) => double.tryParse(s.replaceAll(RegExp(r'[^0-9.\-]'), '')) ?? 0;

  /// CSV ko jaanch kar plan (abhi kuch save nahi hota).
  static Future<ImportPlan> plan(List<List<String>> csv) async {
    if (csv.isEmpty) return ImportPlan([], []);
    final head = csv.first.map((h) => _aliases[_norm(h)] ?? '').toList();
    if (!head.contains('name') || !head.contains('class')) {
      throw ArgumentError('The first row must have column names — at least "name" and "class". Download the template.');
    }
    final classes = await ClassRepo.all();
    String key(String name, String section) => '${_norm(name)}|${_norm(section)}';
    final byKey = {for (final c in classes) key(c.name, c.section): c};
    final byLabel = {for (final c in classes) _norm(c.label): c};
    final usedCodes = (await GymDb.instance.rows('SELECT code FROM students WHERE deleted = 0')).map((r) => mStr(r, 'code').toUpperCase()).toSet();
    var next = int.tryParse((await StudentRepo.nextCode()).split('-').last) ?? 1;
    final prefix = (await StudentRepo.nextCode()).split('-').first;
    final newClasses = <String>{};
    final rows = <ImportRow>[];
    // Duplicate pakarna: naam + walid + class (app mein pehle se, ya isi file mein dobara).
    String person(String n, String f, String c) => '${_norm(n)}|${_norm(f)}|${_norm(c)}';
    final existing = <String, String>{
      for (final x in await StudentRepo.summaries(status: '')) person(x.student.name, x.student.fatherName, x.className): x.student.code,
    };
    final inFile = <String, int>{};
    for (var i = 1; i < csv.length; i++) {
      final r = csv[i];
      String v(String k) {
        final idx = head.indexOf(k);
        return idx < 0 || idx >= r.length ? '' : r[idx].trim();
      }

      final errors = <String>[];
      final warnings = <String>[];
      final name = v('name');
      if (name.isEmpty) errors.add('name missing');
      final cName = v('class');
      final sec = v('section');
      if (cName.isEmpty) errors.add('class missing');
      final cls = byKey[key(cName, sec)] ?? (sec.isEmpty ? byLabel[_norm(cName)] : null);
      final label = sec.isEmpty ? cName : '$cName - $sec';
      if (cls == null && cName.isNotEmpty) newClasses.add(label);
      var code = v('admission_no').toUpperCase();
      if (code.isEmpty) {
        do {
          code = '$prefix-${(next++).toString().padLeft(4, '0')}';
        } while (usedCodes.contains(code));
      } else if (usedCodes.contains(code)) {
        errors.add('admission no $code already exists');
      }
      usedCodes.add(code);
      final adm = v('admission_date');
      final admD = adm.isEmpty ? Fmt.todayYmd() : date(adm);
      if (admD == null) warnings.add('admission date "$adm" not understood — today used');
      final dob = v('dob');
      final dobD = dob.isEmpty ? null : date(dob);
      if (dob.isNotEmpty && dobD == null) warnings.add('date of birth "$dob" not understood — skipped');
      final g = _norm(v('gender'));
      final gender = g.startsWith('f') || g == 'girl' || g == 'larki' ? 'female' : (g.isEmpty ? '' : 'male');
      final dues = _num(v('previous_dues'));
      if (dues < 0) errors.add('previous dues cannot be negative');
      if (name.isNotEmpty && cName.isNotEmpty) {
        final pk = person(name, v('father_name'), cls?.label ?? label);
        if (existing.containsKey(pk)) {
          errors.add('already in the app (${existing[pk]}) — skipped');
        } else if (inFile.containsKey(pk)) {
          errors.add('same student again (line ${inFile[pk]}) — skipped');
        } else {
          inFile[pk] = i + 1;
        }
      }
      rows.add(ImportRow(
        i + 1,
        Student(
          id: '',
          code: code,
          name: name,
          fatherName: v('father_name'),
          rollNo: v('roll_no'),
          phone: v('phone'),
          phone2: v('phone2'),
          gender: gender,
          dob: dobD,
          bForm: v('b_form'),
          address: v('address'),
          classId: cls?.id,
          admissionDate: admD ?? Fmt.todayYmd(),
          concession: _num(v('concession')).abs(),
          transportFee: _num(v('transport_fee')).abs(),
          familyCode: v('family_code'),
        ),
        cls?.label ?? label,
        dues,
        errors,
        warnings,
      ));
    }
    return ImportPlan(rows, newClasses.toList()..sort());
  }

  /// Sahi lines save (aik transaction). Nayi classes fee 0 ke saath banti hain. Wapas: kitne students.
  static Future<int> run(ImportPlan plan) async {
    Perm.require(Perm.canManage, 'import students');
    final good = plan.rows.where((r) => r.ok).toList();
    if (good.isEmpty) return 0;
    await StudentRepo.checkDemoLimit(good.length);
    // Nayi classes pehle.
    final created = <String, String>{}; // label -> id
    final existing = await ClassRepo.all();
    var sort = existing.length;
    for (final label in plan.newClasses) {
      final parts = label.split(' - ');
      final id = await ClassRepo.create(SchoolClass(id: '', name: parts.first.trim(), section: parts.length > 1 ? parts.sublist(1).join(' - ').trim() : '', sort: sort++));
      created[label] = id;
    }
    final withDues = good.where((r) => r.previousDues > 0).length;
    final nos = await ChallanRepo.reserveNumbers(withDues);
    var k = 0;
    final today = Fmt.todayYmd();
    await GymDb.instance.atomic((tx) async {
      for (final r in good) {
        final map = r.student.toMap();
        map['class_id'] = r.student.classId ?? created[r.classLabel];
        final sid = await tx.insert('students', map);
        if (r.previousDues > 0) {
          final chId = await tx.insert('challans', {
            'student_id': sid,
            'class_id': map['class_id'],
            'kind': 'opening',
            'month': '',
            'challan_no': nos[k++],
            'issue_date': today,
            'due_date': today,
            'gross': r.previousDues,
            'discount': 0,
            'fine': 0,
            'total': r.previousDues,
            'note': 'Previous balance (import)',
            'status': 'active',
          });
          await tx.insert('challan_items', {'challan_id': chId, 'head': 'Previous balance', 'amount': r.previousDues});
        }
      }
    });
    await Audit.log('import', entity: 'students', summary: '${good.length} students imported${withDues > 0 ? ' · $withDues with previous dues' : ''}');
    return good.length;
  }
}

// =====================================================================================================
// Exports
// =====================================================================================================

class CsvExports {
  CsvExports._();

  static Future<String> students({String? classId, String status = ''}) async {
    final l = await StudentRepo.summaries(classId: classId, status: status);
    return Csv.save('students-${Fmt.todayYmd()}.csv', [
      [...studentImportHeaders.where((h) => h != 'previous_dues'), 'status', 'billed', 'paid', 'dues', 'advance', 'last_paid'],
      for (final s in l)
        () {
          final st = s.student;
          final parts = s.className.split(' - ');
          return [
            st.name, st.fatherName, parts.first, parts.length > 1 ? parts.sublist(1).join(' - ') : '', st.rollNo, st.phone, st.phone2,
            st.gender, st.code, st.admissionDate ?? '', st.dob ?? '', st.bForm, st.address, st.concession, st.transportFee,
            st.familyCode, st.status, s.billed, s.paid, s.dues, s.advance, s.lastPaidOn ?? '',
          ];
        }(),
    ]);
  }

  static Future<String> defaulters(List<Defaulter> list) => Csv.save('defaulters-${Fmt.todayYmd()}.csv', [
        ['admission_no', 'name', 'father_name', 'class', 'roll_no', 'phone', 'unpaid', 'dues', 'last_paid'],
        for (final d in list)
          [
            d.s.student.code, d.s.student.name, d.s.student.fatherName, d.s.className, d.s.student.rollNo, d.s.student.phone,
            d.months.join(' | '), d.s.dues, d.s.lastPaidOn ?? '',
          ],
      ]);

  static Future<String> collection(String from, String to) async {
    final l = await PaymentRepo.between(from, to);
    return Csv.save('fee-collection-$from-to-$to.csv', [
      ['date', 'receipt_no', 'admission_no', 'student', 'father_name', 'class', 'method', 'amount', 'kind', 'note', 'received_by'],
      for (final p in l)
        [p.paidOn, p.receiptNo, p.studentCode, p.studentName, p.fatherName, p.className, p.method, p.amount, p.kind, p.note, p.receivedBy],
    ]);
  }

  static Future<String> expenses(String from, String to) async {
    final l = await ExpenseRepo.between(from, to);
    return Csv.save('expenses-$from-to-$to.csv', [
      ['date', 'category', 'amount', 'paid_to', 'method', 'note'],
      for (final e in l) [e.date, e.category, e.amount, e.paidTo, e.method, e.note],
    ]);
  }

  static Future<String> challans(String ym) async {
    final l = await ChallanRepo.ofMonth(ym, includeCancelled: true);
    return Csv.save('challans-$ym.csv', [
      ['challan_no', 'admission_no', 'student', 'class', 'for', 'issue_date', 'due_date', 'gross', 'concession', 'fine', 'total', 'status'],
      for (final c in l)
        [c.challanNo, c.studentCode, c.studentName, c.className, c.title, c.issueDate, c.dueDate, c.gross, c.discount, c.fine, c.total, c.status],
    ]);
  }
}
