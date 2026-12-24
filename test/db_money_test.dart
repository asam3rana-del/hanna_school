import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:hanna_school/db/gym_db.dart';
import 'package:hanna_school/db/school_more_repo.dart';
import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/db/user_repository.dart';
import 'package:hanna_school/models/models.dart';
import 'package:hanna_school/models/school_models.dart';
import 'package:hanna_school/services/csv_io.dart';
import 'package:hanna_school/services/session.dart';
import 'package:hanna_school/utils/fmt.dart';

/// Asli SQLite (ffi) par paison ka hisaab: challan, baqaya, FIFO, refund, tankhwah, haazri, natija.
void main() {
  late String classId;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    GymDb.activeFile = 'hs_test_${DateTime.now().microsecondsSinceEpoch}.db';
    Session.username = 'owner';
    Session.displayName = 'Owner';
    Session.role = 'admin';
    classId = await ClassRepo.create(const SchoolClass(id: '', name: 'Class 1', monthlyFee: 2000, admissionFee: 1000));
  });

  tearDownAll(() async {
    final p = await GymDb.instance.path;
    await GymDb.instance.close();
    try {
      File(p).deleteSync();
    } catch (_) {}
  });

  Future<Student> newStudent(String name, {double concession = 0, double transport = 0, String family = ''}) async {
    final code = await StudentRepo.nextCode();
    final id = await StudentRepo.create(Student(
      id: '',
      code: code,
      name: name,
      classId: classId,
      admissionDate: Fmt.todayYmd(),
      concession: concession,
      transportFee: transport,
      familyCode: family,
    ));
    return (await StudentRepo.get(id))!;
  }

  test('monthly challans: fee - concession + transport, never twice for the same month', () async {
    final a = await newStudent('Ali', concession: 500, transport: 1500);
    final n1 = await ChallanRepo.generateMonthly(
        ym: '2026-11', classIds: {classId}, issueDate: DateTime.utc(2026, 11, 1), dueDate: DateTime.utc(2026, 11, 10));
    expect(n1, greaterThanOrEqualTo(1));
    final again = await ChallanRepo.generateMonthly(
        ym: '2026-11', classIds: {classId}, issueDate: DateTime.utc(2026, 11, 1), dueDate: DateTime.utc(2026, 11, 10));
    expect(again, 0);
    final chs = (await ChallanRepo.forStudent(a.id)).where((c) => c.month == '2026-11').toList();
    expect(chs.length, 1);
    expect(chs.single.total, 2000 - 500 + 1500);
    expect(chs.single.id, ChallanRepo.monthlyId(a.id, '2026-11'));
    expect(await PaymentRepo.balanceOf(a.id), 3000);
  });

  test('payments: partial, FIFO months, advance and refund', () async {
    final s = await newStudent('Sara');
    await ChallanRepo.generateMonthly(ym: '2026-09', classIds: {classId}, issueDate: DateTime.utc(2026, 9, 1), dueDate: DateTime.utc(2026, 9, 10));
    await ChallanRepo.generateMonthly(ym: '2026-10', classIds: {classId}, issueDate: DateTime.utc(2026, 10, 1), dueDate: DateTime.utc(2026, 10, 10));
    expect(await PaymentRepo.balanceOf(s.id), 4000);

    await PaymentRepo.create(studentId: s.id, amount: 2500, method: 'Cash');
    final unpaid = await StudentRepo.unpaidChallans(s.id);
    expect(unpaid.length, 1);
    expect(unpaid.single.$1.month, '2026-10'); // September poora ada (purana pehle)
    expect(unpaid.single.$2, 1500);

    final p2 = await PaymentRepo.create(studentId: s.id, amount: 2000, method: 'JazzCash');
    expect(await PaymentRepo.balanceOf(s.id), -500); // advance
    final sum = (await StudentRepo.summary(s.id))!;
    expect(sum.advance, 500);
    expect(sum.dues, 0);

    await PaymentRepo.refund(p2, amount: 500, method: 'Cash', reason: 'extra');
    expect(await PaymentRepo.balanceOf(s.id), 0);
    await expectLater(PaymentRepo.refund(p2, amount: 2000, method: 'Cash'), throwsArgumentError);
  });

  test('cancel and edit challan change the dues', () async {
    final s = await newStudent('Usman');
    await ChallanRepo.generateMonthly(ym: '2026-08', classIds: {classId}, issueDate: DateTime.utc(2026, 8, 1), dueDate: DateTime.utc(2026, 8, 10));
    final c = (await ChallanRepo.forStudent(s.id)).firstWhere((x) => x.month == '2026-08');
    final items = await ChallanRepo.items(c.id);
    await ChallanRepo.editAmounts(c, {items.first.id: 1800}, discount: 100, fine: 50);
    expect(await PaymentRepo.balanceOf(s.id), 1800 - 100 + 50);
    await ChallanRepo.cancel(c.id);
    expect(await PaymentRepo.balanceOf(s.id), 0);
  });

  test('admission charge + previous dues on new student', () async {
    final code = await StudentRepo.nextCode();
    final id = await StudentRepo.create(
        Student(id: '', code: code, name: 'Hina', classId: classId, admissionDate: Fmt.todayYmd()),
        admissionCharge: 1000,
        openingDues: 3000);
    expect(await PaymentRepo.balanceOf(id), 4000);
    await expectLater(StudentRepo.create(Student(id: '', code: code, name: 'Copy', classId: classId)), throwsArgumentError);
  });

  test('sibling discount applies to the second child only', () async {
    final first = await newStudent('Bilal', family: 'F-1');
    final second = await newStudent('Bisma', family: 'F-1');
    await GymSettings.set('sibling_pct', '10');
    await ChallanRepo.generateMonthly(ym: '2026-07', classIds: {classId}, issueDate: DateTime.utc(2026, 7, 1), dueDate: DateTime.utc(2026, 7, 10));
    final c1 = (await ChallanRepo.forStudent(first.id)).firstWhere((x) => x.month == '2026-07');
    final c2 = (await ChallanRepo.forStudent(second.id)).firstWhere((x) => x.month == '2026-07');
    expect(c1.total, 2000);
    expect(c2.total, 1800);
  });

  test('attendance: one line per student per day, re-marking replaces', () async {
    final s = await newStudent('Zain');
    final d = Fmt.todayYmd();
    await AttendanceRepo.save(classId, d, {s.id: Att.absent});
    await AttendanceRepo.save(classId, d, {s.id: Att.present});
    final rows = await GymDb.instance.rows('SELECT id FROM attendance WHERE student_id = ? AND deleted = 0', [s.id]);
    expect(rows.length, 1);
    expect(rows.single['id'], AttendanceRepo.idFor(s.id, d));
    final sum = await AttendanceRepo.studentSummary(s.id, d, d);
    expect(sum.days, 1);
    expect(sum.present, 1);
    // Doosre device se aayi purani duplicate line bhi aik hi din gini jaye.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await GymDb.instance.insert('attendance', {'student_id': s.id, 'class_id': classId, 'date': d, 'status': Att.absent});
    final sum2 = await AttendanceRepo.studentSummary(s.id, d, d);
    expect(sum2.days, 1);
    expect(sum2.absent, 1); // aakhri likhi hui
  });

  test('salary goes to expenses; advance is recovered', () async {
    final id = await StaffRepo.create(const Staff(id: '', name: 'Miss Ayesha', designation: 'Teacher', salary: 30000));
    final st = (await StaffRepo.get(id))!;
    expect(st.salary, 30000);
    final raw = await GymDb.instance.rows('SELECT salary FROM staff WHERE id = ?', [id]);
    expect(raw.single['salary'], 0); // raqam staff_pay mein — teacher devices par nahi jati
    await SalaryRepo.advance(staff: st, amount: 5000, method: 'Cash');
    expect(await SalaryRepo.advanceBalance(id), 5000);
    final e = await SalaryRepo.pay(staff: st, ym: '2026-11', basic: 30000, advanceCut: 5000, method: 'Cash', date: DateTime.utc(2026, 11, 30));
    expect(e.net, 25000);
    expect(await SalaryRepo.advanceBalance(id), 0);
    expect(await ExpenseRepo.total('2026-11-30', '2026-11-30'), 25000);
    await expectLater(SalaryRepo.pay(staff: st, ym: '2026-12', basic: 1000, advanceCut: 1, method: 'Cash'), throwsArgumentError);
    await SalaryRepo.delete(e);
    expect(await ExpenseRepo.total('2026-11-30', '2026-11-30'), 0);
  });

  test('exam result: positions, incomplete marks get no position', () async {
    final s1 = await newStudent('Top');
    final s2 = await newStudent('Second');
    final s3 = await newStudent('Half');
    await SubjectRepo.save(Subject(id: '', classId: classId, name: 'Maths'));
    await SubjectRepo.save(Subject(id: '', classId: classId, name: 'English'));
    final subs = await SubjectRepo.forClass(classId);
    final maths = subs.firstWhere((x) => x.name == 'Maths');
    final eng = subs.firstWhere((x) => x.name == 'English');
    final exam = await ExamRepo.save(const Exam(id: '', name: 'Mid Term'));
    await ExamRepo.saveMarks(exam, maths, {s1.id: (90.0, false), s2.id: (70.0, false), s3.id: (99.0, false)});
    await ExamRepo.saveMarks(exam, eng, {s1.id: (80.0, false), s2.id: (20.0, false)});
    await ExamRepo.saveMarks(exam, eng, {s1.id: (85.0, false)}); // dobara: badle, nayi line nahi
    final rows = await ExamRepo.results(exam, classId);
    final r1 = rows.firstWhere((r) => r.studentId == s1.id);
    final r2 = rows.firstWhere((r) => r.studentId == s2.id);
    final r3 = rows.firstWhere((r) => r.studentId == s3.id);
    expect(r1.obtained, 175);
    expect(r1.position, 1);
    expect(r1.passed, isTrue);
    expect(r2.position, 2);
    expect(r2.passed, isFalse); // English 20%
    expect(r3.missing, 1);
    expect(r3.position, 0);
    expect(r3.passed, isFalse);
    final n = await GymDb.instance.count('SELECT COUNT(*) FROM marks WHERE exam_id = ? AND student_id = ? AND deleted = 0', [exam, s1.id]);
    expect(n, 2);
  });

  test('excel/csv import: students, new class, previous dues, bad lines skipped', () async {
    final csv = Csv.parse('Student Name,Father,Class,Section,Roll No,Phone,Previous Dues,DOB\n'
        'Imran,Aslam,Class 1,,5,0300-1111111,2500,05/06/2016\n'
        'Nadia,Aslam,Class 9,B,1,0300-1111111,0,\n'
        ',No Name,Class 1,,,,,\n'
        'Kashif,Riaz,,,,,,\n');
    final plan = await StudentImport.plan(csv);
    expect(plan.rows.length, 4);
    expect(plan.okCount, 2);
    expect(plan.newClasses, ['Class 9 - B']);
    final n = await StudentImport.run(plan);
    expect(n, 2);
    final found = await StudentRepo.search('Imran');
    expect(found.single.dues, 2500);
    expect(found.single.student.dob, '2016-06-05');
    final nadia = (await StudentRepo.search('Nadia')).single;
    expect(nadia.className, 'Class 9 - B');
    // Dobara wahi file: admission no naye bante hain, magar class dobara nahi banti.
    final again = await StudentImport.plan(csv);
    expect(again.newClasses, isEmpty);
  });

  test('student with payments cannot be deleted; without payments can', () async {
    final paid = await newStudent('Paid Boy');
    await ChallanRepo.createSingle(student: paid, kind: 'charge', items: [('Books', 500)]);
    await PaymentRepo.create(studentId: paid.id, amount: 500, method: 'Cash');
    await expectLater(StudentRepo.delete(paid.id), throwsArgumentError);
    final wrong = await newStudent('Wrong Entry');
    await StudentRepo.delete(wrong.id);
    expect(await StudentRepo.get(wrong.id), isNull);
  });

  test('duplicate admission numbers (from two devices) are found and fixed', () async {
    final a = await newStudent('Dup One');
    // Doosre device ne wahi number diya (sync se aaya).
    await GymDb.instance.insert('students', {'code': a.code, 'name': 'Dup Two', 'class_id': classId, 'status': 'active'});
    expect((await StudentRepo.duplicateCodes()).containsKey(a.code.toUpperCase()), isTrue);
    final n = await StudentRepo.fixDuplicateCodes();
    expect(n, 1);
    expect(await StudentRepo.duplicateCodes(), isEmpty);
    expect((await StudentRepo.get(a.id))!.code, a.code); // pehla wala apna number rakhta hai
  });

  test('old balance is paid first (FIFO), even with a backdated monthly challan', () async {
    final code = await StudentRepo.nextCode();
    final id = await StudentRepo.create(Student(id: '', code: code, name: 'Old Dues', classId: classId, admissionDate: Fmt.todayYmd()),
        openingDues: 1000);
    await ChallanRepo.generateMonthly(ym: '2026-06', classIds: {classId}, issueDate: DateTime.utc(2026, 6, 1), dueDate: DateTime.utc(2026, 6, 10));
    await PaymentRepo.create(studentId: id, amount: 1000, method: 'Cash');
    final unpaid = await StudentRepo.unpaidChallans(id);
    expect(unpaid.single.$1.month, '2026-06');
  });

  test('import skips students already in the app and repeats in the file', () async {
    final csv = Csv.parse('name,father_name,class\nRepeat Kid,Abbu,Class 1\nRepeat Kid,Abbu,Class 1\n');
    final first = await StudentImport.plan(csv);
    expect(first.okCount, 1);
    await StudentImport.run(first);
    final second = await StudentImport.plan(Csv.parse('name,father_name,class\nRepeat Kid,Abbu,Class 1\n'));
    expect(second.okCount, 0);
  });
}
