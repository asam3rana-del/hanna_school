import '../models/models.dart';
import '../models/school_models.dart';
import '../services/audit.dart';
import '../services/perm.dart';
import '../services/session.dart';
import '../utils/fmt.dart';
import 'gym_db.dart';
import 'school_repo.dart';

GymDb get _db => GymDb.instance;

String get _byUser => Session.displayName.isEmpty ? (Session.username ?? '') : Session.displayName;

const String _classLabel = "CASE WHEN c.section IS NULL OR c.section = '' THEN c.name ELSE c.name || ' - ' || c.section END";

// =====================================================================================================
// Students ki haazri
// =====================================================================================================

class AttendanceRepo {
  AttendanceRepo._();

  /// Class ki aik din ki haazri: student_id -> status.
  /// Har student + din ki pakki id: do devices aik hi class ki haazri lagayein to sync par aik hi line bane.
  static String idFor(String studentId, String date) => 'att_${studentId}_$date';

  static Future<Map<String, String>> forClassDay(String classId, String date) async {
    final r = await _db.rows(
        'SELECT student_id, status FROM attendance WHERE deleted = 0 AND class_id = ? AND date = ? ORDER BY updated_at', [classId, date]);
    return {for (final x in r) mStr(x, 'student_id'): mStr(x, 'status')};
  }

  /// Poori class ki haazri aik dafa mein (pehle se lagi ho to badal deta hai).
  static Future<void> save(String classId, String date, Map<String, String> marks) async {
    if (date.compareTo(Fmt.todayYmd()) > 0) throw ArgumentError('Attendance cannot be marked for a future date');
    await _db.atomic((tx) async {
      final old = await tx.rows('SELECT id, student_id, status FROM attendance WHERE deleted = 0 AND date = ? AND class_id = ?', [date, classId]);
      final byStudent = {for (final x in old) mStr(x, 'student_id'): x};
      for (final e in marks.entries) {
        final prev = byStudent[e.key];
        if (prev == null) {
          await tx.insert('attendance', {'id': idFor(e.key, date), 'student_id': e.key, 'class_id': classId, 'date': date, 'status': e.value});
        } else if (mStr(prev, 'status') != e.value) {
          await tx.update('attendance', mStr(prev, 'id'), {'status': e.value});
        }
      }
    });
  }

  /// Aik student ki [from]..[to] haazri.
  static Future<AttSummary> studentSummary(String studentId, String from, String to) async {
    // Aik din ki do lines (purane sync se) ho to aakhri wali ginein.
    final r = await _db.rows(
        'SELECT status, MAX(updated_at) AS u FROM attendance WHERE deleted = 0 AND student_id = ? AND date >= ? AND date <= ? GROUP BY date',
        [studentId, from, to]);
    var s = const AttSummary();
    for (final x in r) {
      s = s.add(mStr(x, 'status'));
    }
    return s;
  }

  /// Student ki haaliya ghair-haaziriyan (tareekh, status).
  static Future<List<(String, String)>> studentDays(String studentId, {int limit = 60}) async {
    final r = await _db.rows(
        'SELECT date, status, MAX(updated_at) AS u FROM attendance WHERE deleted = 0 AND student_id = ? GROUP BY date ORDER BY date DESC LIMIT $limit',
        [studentId]);
    return [for (final x in r) (mStr(x, 'date'), mStr(x, 'status'))];
  }

  /// Class ka mahina: student_id -> (date -> status).
  static Future<Map<String, Map<String, String>>> classMonth(String classId, String ym) async {
    final (f, t) = monthRange(ym);
    final r = await _db.rows(
        'SELECT student_id, date, status, MAX(updated_at) AS u FROM attendance WHERE deleted = 0 AND class_id = ? AND date >= ? AND date <= ? '
        'GROUP BY student_id, date',
        [classId, f, t]);
    final out = <String, Map<String, String>>{};
    for (final x in r) {
      (out[mStr(x, 'student_id')] ??= {})[mStr(x, 'date')] = mStr(x, 'status');
    }
    return out;
  }

  /// Aaj: (kitne students ki haazri lagi, haazir, ghair-haazir, kitni classes baqi).
  static Future<(int, int, int, int)> todayStats() async {
    final d = Fmt.todayYmd();
    final r = await _db.rows(
        'SELECT x.status, COUNT(*) AS n FROM (SELECT a.student_id, a.status, MAX(a.updated_at) AS u FROM attendance a '
        'JOIN students s ON s.id = a.student_id AND s.deleted = 0 WHERE a.deleted = 0 AND a.date = ? GROUP BY a.student_id) x '
        'GROUP BY x.status',
        [d]);
    var marked = 0, present = 0, absent = 0;
    for (final x in r) {
      final n = mInt(x, 'n');
      marked += n;
      final st = mStr(x, 'status');
      if (Att.counts(st)) present += n;
      if (st == Att.absent) absent += n;
    }
    final pending = await _db.count(
        "SELECT COUNT(*) FROM classes c WHERE c.deleted = 0 AND c.active = 1 AND EXISTS (SELECT 1 FROM students s WHERE s.class_id = c.id "
        "AND s.deleted = 0 AND s.status = 'active') AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.class_id = c.id AND a.date = ? AND a.deleted = 0)",
        [d]);
    return (marked, present, absent, pending);
  }
}

// =====================================================================================================
// Staff + staff haazri
// =====================================================================================================

const String _staffCols = 'st.id, st.code, st.name, st.father_name, st.designation, st.subject, st.phone, st.cnic, st.address, '
    'st.qualification, st.join_date, COALESCE(sp.salary, st.salary, 0) AS salary, st.class_id, st.status, st.left_on, st.notes, '
    'CASE WHEN st.photo IS NOT NULL AND length(st.photo) > 0 THEN 1 ELSE 0 END AS has_photo';

/// Tankhwah alag table mein (teacher devices par sync nahi hoti).
const String _staffFrom = 'staff st LEFT JOIN staff_pay sp ON sp.id = st.id AND sp.deleted = 0';

class StaffRepo {
  StaffRepo._();

  static const designations = [
    'Principal', 'Vice Principal', 'Teacher', 'Senior Teacher', 'Clerk / Accountant', 'Receptionist', 'Driver', 'Guard', 'Peon / Aaya',
    'Other',
  ];

  static Future<List<Staff>> all({String status = 'active'}) async {
    final r = await _db.rows(
        'SELECT $_staffCols FROM $_staffFrom WHERE st.deleted = 0 ${status.isEmpty ? '' : 'AND st.status = ?'} ORDER BY st.name COLLATE NOCASE',
        status.isEmpty ? const [] : [status]);
    return r.map(Staff.fromMap).toList();
  }

  static Future<Staff?> get(String id) async {
    final r = await _db.rows('SELECT $_staffCols FROM $_staffFrom WHERE st.id = ? AND st.deleted = 0', [id]);
    return r.isEmpty ? null : Staff.fromMap(r.first);
  }

  static Future<String?> photo(String id) async {
    final r = await _db.rows('SELECT photo FROM staff WHERE id = ?', [id]);
    if (r.isEmpty) return null;
    final v = r.first['photo'];
    return (v == null || '$v'.isEmpty) ? null : '$v';
  }

  static Future<String> nextCode() async {
    final r = await _db.rows("SELECT code FROM staff WHERE code LIKE 'T-%'");
    var maxN = 0;
    for (final x in r) {
      final n = int.tryParse(mStr(x, 'code').substring(2)) ?? 0;
      if (n > maxN) maxN = n;
    }
    return 'T-${(maxN + 1).toString().padLeft(3, '0')}';
  }

  static void _validate(Staff s) {
    if (s.name.trim().isEmpty) throw ArgumentError('Enter name');
    if (!s.salary.isFinite || s.salary < 0) throw ArgumentError('Salary cannot be negative');
  }

  static Future<void> _setPay(GymTx tx, String staffId, double salary) async {
    final old = await tx.rows('SELECT id FROM staff_pay WHERE id = ?', [staffId]);
    if (old.isEmpty) {
      await tx.insert('staff_pay', {'id': staffId, 'salary': salary});
    } else {
      await tx.update('staff_pay', staffId, {'salary': salary, 'deleted': 0});
    }
  }

  static Future<String> create(Staff s, {String? photo}) async {
    Perm.require(Perm.canStaff, 'staff');
    _validate(s);
    final m = s.toMap()..['salary'] = 0;
    if (photo != null) m['photo'] = photo;
    return _db.atomic((tx) async {
      final id = await tx.insert('staff', m);
      if (Perm.canSalary) await _setPay(tx, id, s.salary);
      return id;
    });
  }

  static Future<void> save(Staff s, {String? photo, bool removePhoto = false}) async {
    Perm.require(Perm.canStaff, 'staff');
    _validate(s);
    final m = s.toMap()..['salary'] = 0;
    if (photo != null) m['photo'] = photo;
    if (removePhoto) m['photo'] = '';
    await _db.atomic((tx) async {
      await tx.update('staff', s.id, m);
      if (Perm.canSalary) await _setPay(tx, s.id, s.salary);
    });
  }

  static Future<void> setStatus(String id, String status) async {
    Perm.require(Perm.canStaff, 'staff');
    await _db.update('staff', id, {'status': status, 'left_on': status == 'active' ? null : Fmt.todayYmd()});
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.isOwner, 'delete staff');
    final s = await get(id);
    await _db.softDelete('staff', id);
    await Audit.log('staff_delete', entity: 'staff', entityId: id, summary: s == null ? id : '${s.code} ${s.name}');
  }

  static Future<Map<String, String>> attendanceDay(String date) async {
    final r = await _db.rows('SELECT staff_id, status FROM staff_attendance WHERE deleted = 0 AND date = ? ORDER BY updated_at', [date]);
    return {for (final x in r) mStr(x, 'staff_id'): mStr(x, 'status')};
  }

  static Future<void> saveAttendance(String date, Map<String, String> marks) async {
    Perm.require(Perm.canStaff, 'staff attendance');
    if (date.compareTo(Fmt.todayYmd()) > 0) throw ArgumentError('Attendance cannot be marked for a future date');
    await _db.atomic((tx) async {
      final old = await tx.rows('SELECT id, staff_id, status FROM staff_attendance WHERE deleted = 0 AND date = ?', [date]);
      final by = {for (final x in old) mStr(x, 'staff_id'): x};
      for (final e in marks.entries) {
        final prev = by[e.key];
        if (prev == null) {
          await tx.insert('staff_attendance', {'id': 'satt_${e.key}_$date', 'staff_id': e.key, 'date': date, 'status': e.value});
        } else if (mStr(prev, 'status') != e.value) {
          await tx.update('staff_attendance', mStr(prev, 'id'), {'status': e.value});
        }
      }
    });
  }

  static Future<AttSummary> monthSummary(String staffId, String ym) async {
    final (f, t) = monthRange(ym);
    final r = await _db.rows(
        'SELECT status, MAX(updated_at) AS u FROM staff_attendance WHERE deleted = 0 AND staff_id = ? AND date >= ? AND date <= ? GROUP BY date',
        [staffId, f, t]);
    var s = const AttSummary();
    for (final x in r) {
      s = s.add(mStr(x, 'status'));
    }
    return s;
  }
}

// =====================================================================================================
// Tankhwah + peshgi
// =====================================================================================================

class SalaryRepo {
  SalaryRepo._();

  static const _join = 'SELECT sa.*, st.name AS staff_name, st.designation FROM salaries sa LEFT JOIN staff st ON st.id = sa.staff_id '
      'WHERE sa.deleted = 0';

  static Future<List<SalaryEntry>> forStaff(String staffId) async {
    final r = await _db.rows('$_join AND sa.staff_id = ? ORDER BY sa.paid_on DESC, sa.created_at DESC', [staffId]);
    return r.map(SalaryEntry.fromMap).toList();
  }

  static Future<List<SalaryEntry>> ofMonth(String ym) async {
    final r = await _db.rows("$_join AND sa.kind = 'salary' AND sa.month = ? ORDER BY st.name COLLATE NOCASE", [ym]);
    return r.map(SalaryEntry.fromMap).toList();
  }

  static Future<SalaryEntry?> get(String id) async {
    final r = await _db.rows('$_join AND sa.id = ?', [id]);
    return r.isEmpty ? null : SalaryEntry.fromMap(r.first);
  }

  /// Peshgi jo abhi tankhwah se nahi kati.
  static Future<double> advanceBalance(String staffId) async {
    final given = await _db.sum(
        "SELECT COALESCE(SUM(net), 0) FROM salaries WHERE deleted = 0 AND staff_id = ? AND kind = 'advance'", [staffId]);
    final cut = await _db.sum(
        "SELECT COALESCE(SUM(advance_cut), 0) FROM salaries WHERE deleted = 0 AND staff_id = ? AND kind = 'salary'", [staffId]);
    return given - cut;
  }

  static Future<bool> paidFor(String staffId, String ym) async =>
      await _db.count("SELECT COUNT(*) FROM salaries WHERE deleted = 0 AND staff_id = ? AND kind = 'salary' AND month = ?", [staffId, ym]) > 0;

  static String _category(Staff s) {
    final d = s.designation.toLowerCase();
    return d.contains('teach') || d.contains('principal') ? 'Teacher Salaries' : 'Staff Salaries';
  }

  /// Tankhwah: kharche (expenses) mein bhi khud darj hoti hai, taake reports mein munafa sahi aaye.
  static Future<SalaryEntry> pay({
    required Staff staff,
    required String ym,
    required double basic,
    double allowance = 0,
    double deduction = 0,
    double advanceCut = 0,
    required String method,
    DateTime? date,
    String note = '',
  }) async {
    Perm.require(Perm.canSalary, 'salary');
    for (final v in [basic, allowance, deduction, advanceCut]) {
      if (!v.isFinite || v < 0) throw ArgumentError('Amounts cannot be negative');
    }
    final net = basic + allowance - deduction - advanceCut;
    if (net < 0) throw ArgumentError('Net salary cannot be negative');
    if (advanceCut > 0) {
      final bal = await advanceBalance(staff.id);
      if (advanceCut > bal + 0.5) throw ArgumentError('Advance cut is more than the advance balance (${bal.toStringAsFixed(0)})');
    }
    final paidOn = Fmt.ymd(date ?? Fmt.today());
    final month = Challan.monthLabel(ym);
    final id = await _db.atomic((tx) async {
      String? expId;
      if (net > 0) {
        expId = await tx.insert('expenses', {
          'category': _category(staff),
          'amount': net,
          'date': paidOn,
          'note': 'Salary $month · ${staff.name}',
          'paid_to': staff.name,
          'method': method,
        });
      }
      return tx.insert('salaries', {
        'staff_id': staff.id,
        'kind': 'salary',
        'month': ym,
        'basic': basic,
        'allowance': allowance,
        'deduction': deduction,
        'advance_cut': advanceCut,
        'net': net,
        'paid_on': paidOn,
        'method': method,
        'note': note,
        'expense_id': expId,
      });
    });
    await Audit.log('salary', entity: 'salaries', entityId: id, summary: '${staff.name} · $month', amount: net);
    return (await get(id))!;
  }

  static Future<SalaryEntry> advance({required Staff staff, required double amount, required String method, String note = ''}) async {
    Perm.require(Perm.canSalary, 'salary');
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Amount must be positive');
    final today = Fmt.todayYmd();
    final id = await _db.atomic((tx) async {
      final expId = await tx.insert('expenses', {
        'category': _category(staff),
        'amount': amount,
        'date': today,
        'note': 'Advance · ${staff.name}${note.isEmpty ? '' : ' · $note'}',
        'paid_to': staff.name,
        'method': method,
      });
      return tx.insert('salaries', {
        'staff_id': staff.id,
        'kind': 'advance',
        'month': ymOf(Fmt.today()),
        'net': amount,
        'paid_on': today,
        'method': method,
        'note': note,
        'expense_id': expId,
      });
    });
    await Audit.log('salary', entity: 'salaries', entityId: id, summary: '${staff.name} · advance', amount: amount);
    return (await get(id))!;
  }

  static Future<void> delete(SalaryEntry e) async {
    Perm.require(Perm.isOwner || (Perm.canSalary && e.paidOn == Fmt.todayYmd()), 'delete salary');
    final r = await _db.byId('salaries', e.id);
    final expId = r == null ? null : mStrN(r, 'expense_id');
    await _db.atomic((tx) async {
      if (expId != null && expId.isNotEmpty) await tx.update('expenses', expId, {'deleted': 1});
      await tx.update('salaries', e.id, {'deleted': 1});
    });
    await Audit.log('salary_delete', entity: 'salaries', entityId: e.id, summary: '${e.staffName} · ${e.kind} · ${e.paidOn}', amount: e.net);
  }
}

// =====================================================================================================
// Subjects + exams + marks
// =====================================================================================================

class SubjectRepo {
  SubjectRepo._();

  static const defaults = ['English', 'Urdu', 'Mathematics', 'Science', 'Islamiat', 'Social Studies', 'Computer'];

  static Future<List<Subject>> forClass(String classId) async {
    final r = await _db.rows('SELECT * FROM subjects WHERE deleted = 0 AND class_id = ? ORDER BY sort, name COLLATE NOCASE', [classId]);
    return r.map(Subject.fromMap).toList();
  }

  static Future<void> save(Subject s) async {
    Perm.require(Perm.canExams, 'subjects');
    if (s.name.trim().isEmpty) throw ArgumentError('Enter subject name');
    if (!s.totalMarks.isFinite || s.totalMarks <= 0) throw ArgumentError('Total marks must be positive');
    if (s.id.isEmpty) {
      await _db.insert('subjects', s.toMap());
    } else {
      await _db.update('subjects', s.id, s.toMap());
    }
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.canExams, 'subjects');
    await _db.softDelete('subjects', id);
  }

  /// Class ke liye aam subjects (sirf tab jab koi subject na ho).
  static Future<void> addDefaults(String classId) async {
    Perm.require(Perm.canExams, 'subjects');
    final have = (await forClass(classId)).map((e) => e.name.toLowerCase()).toSet();
    var i = have.length;
    for (final n in defaults) {
      if (have.contains(n.toLowerCase())) continue;
      await _db.insert('subjects', Subject(id: '', classId: classId, name: n, sort: i++).toMap());
    }
  }

  /// Aik class ke subjects doosri classes mein bhi (jo un mein na hon).
  static Future<int> copyTo(String fromClassId, List<String> toClassIds) async {
    Perm.require(Perm.canExams, 'subjects');
    final src = await forClass(fromClassId);
    var n = 0;
    for (final cid in toClassIds) {
      if (cid == fromClassId) continue;
      final have = (await forClass(cid)).map((e) => e.name.toLowerCase()).toSet();
      for (final s in src) {
        if (have.contains(s.name.toLowerCase())) continue;
        await _db.insert('subjects', Subject(id: '', classId: cid, name: s.name, totalMarks: s.totalMarks, sort: s.sort).toMap());
        n++;
      }
    }
    return n;
  }
}

class ExamRepo {
  ExamRepo._();

  static Future<List<Exam>> all() async {
    final r = await _db.rows('SELECT * FROM exams WHERE deleted = 0 ORDER BY COALESCE(start_date, \'\') DESC, created_at DESC');
    return r.map(Exam.fromMap).toList();
  }

  static Future<Exam?> get(String id) async {
    final r = await _db.byId('exams', id);
    return r == null ? null : Exam.fromMap(r);
  }

  static Future<String> save(Exam e) async {
    Perm.require(Perm.canExams, 'exams');
    if (e.name.trim().isEmpty) throw ArgumentError('Enter exam name');
    if (e.id.isEmpty) return _db.insert('exams', e.toMap());
    await _db.update('exams', e.id, e.toMap());
    return e.id;
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.isOwner, 'delete exam');
    final e = await get(id);
    await _db.atomic((tx) async {
      final ms = await tx.rows('SELECT id FROM marks WHERE exam_id = ? AND deleted = 0', [id]);
      for (final m in ms) {
        await tx.update('marks', mStr(m, 'id'), {'deleted': 1});
      }
      await tx.update('exams', id, {'deleted': 1});
    });
    await Audit.log('marks_delete', entity: 'exams', entityId: id, summary: e?.name ?? id);
  }

  /// student_id -> subject_id -> Mark.
  static Future<Map<String, Map<String, Mark>>> marksFor(String examId, {String? studentId}) async {
    final r = await _db.rows(
        'SELECT * FROM marks WHERE deleted = 0 AND exam_id = ? ${studentId == null ? '' : 'AND student_id = ?'} ORDER BY updated_at',
        [examId, if (studentId != null) studentId]);
    final out = <String, Map<String, Mark>>{};
    for (final x in r) {
      final m = Mark.fromMap(x);
      (out[m.studentId] ??= {})[m.subjectId] = m;
    }
    return out;
  }

  /// Aik subject ke sab students ke marks (obtained, absent). Khali (null) = mitao / na likho.
  static Future<void> saveMarks(String examId, Subject subject, Map<String, (double?, bool)> values) async {
    final e = await get(examId);
    if (e != null && e.status == 'closed' && !Perm.canExams) throw const PermissionDenied('edit a closed exam');
    await _db.atomic((tx) async {
      final old = await tx.rows('SELECT id, student_id, obtained, absent, total FROM marks WHERE deleted = 0 AND exam_id = ? AND subject_id = ?',
          [examId, subject.id]);
      final by = {for (final x in old) mStr(x, 'student_id'): x};
      for (final v in values.entries) {
        final (ob, absent) = v.value;
        final prev = by[v.key];
        if (ob == null && !absent) {
          if (prev != null && Perm.canExams) await tx.update('marks', mStr(prev, 'id'), {'deleted': 1});
          continue;
        }
        final o = absent ? 0.0 : ob!;
        if (o < 0 || o > subject.totalMarks + 0.001) {
          throw ArgumentError('Marks must be between 0 and ${Fmt.decimal(subject.totalMarks)}');
        }
        if (prev == null) {
          await tx.insert('marks', {
            'id': 'mk_${examId}_${v.key}_${subject.id}',
            'exam_id': examId,
            'student_id': v.key,
            'subject_id': subject.id,
            'total': subject.totalMarks,
            'obtained': o,
            'absent': absent ? 1 : 0,
          });
        } else if ((mDbl(prev, 'obtained') - o).abs() > 0.001 ||
            mBool(prev, 'absent') != absent ||
            (mDbl(prev, 'total') - subject.totalMarks).abs() > 0.001) {
          await tx.update('marks', mStr(prev, 'id'), {'obtained': o, 'absent': absent ? 1 : 0, 'total': subject.totalMarks});
        }
      }
    });
  }

  /// Class ka natija, position ke saath (barabar number = barabar position).
  static Future<List<ResultRow>> results(String examId, String classId) async {
    final students = await StudentRepo.summaries(classId: classId);
    final subjects = await SubjectRepo.forClass(classId);
    final marks = await marksFor(examId);
    final subjectIds = subjects.map((e) => e.id).toSet();
    final studentIds = students.map((e) => e.student.id).toSet();
    // Is class mein jin subjects ke number lag chuke.
    final used = <String>{
      for (final e in marks.entries)
        if (studentIds.contains(e.key)) ...e.value.keys.where(subjectIds.contains),
    };
    final rows = <ResultRow>[];
    for (final s in students) {
      final m = Map<String, Mark>.fromEntries(
          (marks[s.student.id] ?? const <String, Mark>{}).entries.where((e) => subjectIds.contains(e.key)));
      var ob = 0.0, tot = 0.0;
      for (final x in m.values) {
        ob += x.absent ? 0 : x.obtained;
        tot += x.total;
      }
      rows.add(ResultRow(
        studentId: s.student.id,
        name: s.student.name,
        code: s.student.code,
        rollNo: s.student.rollNo,
        fatherName: s.student.fatherName,
        marks: m,
        obtained: ob,
        total: tot,
        missing: m.isEmpty ? 0 : used.where((id) => !m.containsKey(id)).length,
      ));
    }
    // Position sirf unhein jin ke sab subjects ke number lag chuke.
    final ranked = rows.where((r) => r.complete).toList()..sort((a, b) => b.pct.compareTo(a.pct));
    var pos = 0;
    double? last;
    for (var i = 0; i < ranked.length; i++) {
      if (last == null || (ranked[i].pct - last).abs() > 0.0001) pos = i + 1;
      ranked[i].position = pos;
      last = ranked[i].pct;
    }
    rows.sort((a, b) {
      if (a.position == 0 && b.position == 0) return a.name.compareTo(b.name);
      if (a.position == 0) return 1;
      if (b.position == 0) return -1;
      return a.position.compareTo(b.position);
    });
    return rows;
  }

  /// Student ka sab se taaza exam (jis mein marks hon) aur us ka natija.
  static Future<(Exam, ResultRow, List<Subject>, int)?> latestFor(Student s) async {
    if (s.classId == null) return null;
    final r = await _db.rows(
        'SELECT e.* FROM exams e WHERE e.deleted = 0 AND EXISTS (SELECT 1 FROM marks m WHERE m.exam_id = e.id AND m.student_id = ? AND m.deleted = 0) '
        "ORDER BY COALESCE(e.start_date, ''), e.created_at DESC",
        [s.id]);
    if (r.isEmpty) return null;
    final exam = Exam.fromMap(r.last);
    final rows = await results(exam.id, s.classId!);
    final me = rows.where((x) => x.studentId == s.id).firstOrNull;
    if (me == null) return null;
    final subjects = await SubjectRepo.forClass(s.classId!);
    return (exam, me, subjects, rows.where((x) => x.complete).length);
  }
}

// =====================================================================================================
// Timetable, homework, enquiry, notice
// =====================================================================================================

class TimetableRepo {
  TimetableRepo._();

  static Future<List<TimetableSlot>> forClass(String classId) async {
    final r = await _db.rows(
        'SELECT t.*, st.name AS teacher_name FROM timetable t LEFT JOIN staff st ON st.id = t.teacher_id '
        'WHERE t.deleted = 0 AND t.class_id = ? ORDER BY t.day, t.period',
        [classId]);
    return r.map(TimetableSlot.fromMap).toList();
  }

  /// Teacher ka poora hafta (class ke naam ke saath).
  static Future<List<(TimetableSlot, String)>> forTeacher(String staffId) async {
    final r = await _db.rows(
        'SELECT t.*, st.name AS teacher_name, $_classLabel AS class_label FROM timetable t LEFT JOIN staff st ON st.id = t.teacher_id '
        'LEFT JOIN classes c ON c.id = t.class_id WHERE t.deleted = 0 AND t.teacher_id = ? ORDER BY t.day, t.period',
        [staffId]);
    return [for (final x in r) (TimetableSlot.fromMap(x), mStr(x, 'class_label'))];
  }

  /// Class + din + period par aik hi khana; khali subject = mita do.
  static Future<void> setSlot({
    required String classId,
    required int day,
    required int period,
    required String subject,
    String? teacherId,
    String startTime = '',
    String endTime = '',
    bool allDays = false,
  }) async {
    Perm.require(Perm.canTimetable, 'timetable');
    final days = allDays ? [1, 2, 3, 4, 5, 6] : [day];
    // Teacher aik waqt mein do classes mein nahi ho sakta.
    if (teacherId != null && subject.trim().isNotEmpty) {
      for (final d in days) {
        final clash = await _db.rows(
            'SELECT $_classLabel AS class_label FROM timetable t LEFT JOIN classes c ON c.id = t.class_id '
            'WHERE t.deleted = 0 AND t.teacher_id = ? AND t.day = ? AND t.period = ? AND t.class_id != ? LIMIT 1',
            [teacherId, d, period, classId]);
        if (clash.isNotEmpty) {
          throw ArgumentError('This teacher already has period $period on ${TimetableSlot.dayNames[d]} in ${mStr(clash.first, 'class_label')}');
        }
      }
    }
    await _db.atomic((tx) async {
      for (final d in days) {
        final old = await tx.rows('SELECT id FROM timetable WHERE deleted = 0 AND class_id = ? AND day = ? AND period = ?', [classId, d, period]);
        for (final o in old) {
          await tx.update('timetable', mStr(o, 'id'), {'deleted': 1});
        }
        if (subject.trim().isEmpty) continue;
        await tx.insert('timetable', {
          'class_id': classId,
          'day': d,
          'period': period,
          'subject': subject.trim(),
          'teacher_id': teacherId,
          'start_time': startTime.trim(),
          'end_time': endTime.trim(),
        });
      }
    });
  }
}

class HomeworkRepo {
  HomeworkRepo._();

  static Future<List<Homework>> forDate(String date, {String? classId}) async {
    final r = await _db.rows(
        'SELECT h.*, $_classLabel AS class_label FROM homework h LEFT JOIN classes c ON c.id = h.class_id '
        'WHERE h.deleted = 0 AND h.date = ? ${classId == null ? '' : 'AND h.class_id = ?'} ORDER BY c.sort, h.subject',
        [date, if (classId != null) classId]);
    return r.map(Homework.fromMap).toList();
  }

  static Future<void> add({required String classId, required String date, required String subject, required String body}) async {
    if (body.trim().isEmpty) throw ArgumentError('Write the homework');
    await _db.insert('homework', {'class_id': classId, 'date': date, 'subject': subject.trim(), 'body': body.trim(), 'by_user': _byUser});
  }

  static Future<void> update(Homework h, {required String subject, required String body}) async {
    if (body.trim().isEmpty) throw ArgumentError('Write the homework');
    await _db.update('homework', h.id, {'subject': subject.trim(), 'body': body.trim()});
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.canManage, 'delete homework');
    await _db.softDelete('homework', id);
  }
}

class EnquiryRepo {
  EnquiryRepo._();

  static Future<List<Enquiry>> all({bool openOnly = true}) async {
    final r = await _db.rows(
        "SELECT * FROM enquiries WHERE deleted = 0 ${openOnly ? "AND status IN ('new', 'follow')" : ''} "
        "ORDER BY CASE WHEN follow_up IS NULL OR follow_up = '' THEN 1 ELSE 0 END, follow_up, date DESC");
    return r.map(Enquiry.fromMap).toList();
  }

  /// Aaj ya pehle ka follow-up jo abhi khula hai.
  static Future<int> dueCount() => _db.count(
      "SELECT COUNT(*) FROM enquiries WHERE deleted = 0 AND status IN ('new', 'follow') AND follow_up IS NOT NULL AND follow_up != '' AND follow_up <= ?",
      [Fmt.todayYmd()]);

  static Future<String> save(Enquiry e) async {
    if (e.name.trim().isEmpty) throw ArgumentError('Enter student name');
    if (e.id.isEmpty) return _db.insert('enquiries', e.toMap());
    await _db.update('enquiries', e.id, e.toMap());
    return e.id;
  }

  static Future<void> setStatus(String id, String status, {String? studentId}) =>
      _db.update('enquiries', id, {'status': status, if (studentId != null) 'student_id': studentId});

  static Future<void> delete(String id) async {
    Perm.require(Perm.canManage, 'delete enquiry');
    await _db.softDelete('enquiries', id);
  }
}

class NoticeRepo {
  NoticeRepo._();

  static Future<List<Notice>> all({int limit = 100}) async {
    final r = await _db.rows(
        'SELECT n.*, $_classLabel AS class_label FROM notices n LEFT JOIN classes c ON c.id = n.class_id '
        'WHERE n.deleted = 0 ORDER BY n.date DESC, n.created_at DESC LIMIT $limit');
    return r.map(Notice.fromMap).toList();
  }

  static Future<String> create({required String title, required String body, required String audience, String? classId}) async {
    Perm.require(Perm.canNotices, 'notices');
    if (title.trim().isEmpty) throw ArgumentError('Enter a title');
    return _db.insert('notices', {
      'title': title.trim(),
      'body': body.trim(),
      'audience': audience,
      'class_id': classId,
      'date': Fmt.todayYmd(),
      'by_user': _byUser,
    });
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.canNotices, 'notices');
    await _db.softDelete('notices', id);
  }

  /// Paigham kin ko jaye: (naam, phone) — har ghar aik dafa (aik hi phone par bhai behan aik paigham).
  static Future<List<(String, String)>> recipients(String audience, {String? classId}) async {
    if (audience == 'staff') {
      final s = await StaffRepo.all();
      return [for (final x in s) if (x.phone.isNotEmpty) (x.name, x.phone)];
    }
    final list = await StudentRepo.summaries(classId: audience == 'class' ? classId : null);
    final seen = <String>{};
    final out = <(String, String)>[];
    for (final s in list) {
      final ph = s.student.phone.isNotEmpty ? s.student.phone : s.student.phone2;
      final key = ph.replaceAll(RegExp(r'[^0-9]'), '');
      if (key.length < 7 || !seen.add(key.substring(key.length - 7))) continue;
      out.add((s.student.fatherName.isEmpty ? s.student.name : '${s.student.fatherName} (${s.student.name})', ph));
    }
    return out;
  }
}
