// Har kaghaz (receipt, challan, result card, certificate, ID card, timetable, salary slip, report) asli data se
// banta hai, sahi PDF hota hai, aur Urdu naam wala bhi bina crash ke banta hai.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:hanna_school/db/gym_db.dart';
import 'package:hanna_school/db/school_more_repo.dart';
import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/models/school_models.dart';
import 'package:hanna_school/services/pdf_more.dart';
import 'package:hanna_school/services/pdf_service.dart';
import 'package:hanna_school/utils/fmt.dart';

import 'test_seed.dart';

late Seed seed;

void _isPdf(Uint8List b, {int minPages = 1}) {
  expect(b.length, greaterThan(800));
  expect(ascii.decode(b.sublist(0, 5)), '%PDF-');
  final tail = latin1.decode(b.sublist(b.length - 64));
  expect(tail, contains('%%EOF'));
  final pages = RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(b)).length;
  expect(pages, greaterThanOrEqualTo(minPages));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestDb('pdf');
    seed = await seedSchool();
  });

  tearDownAll(() async => GymDb.instance.close());

  test('fee receipt (80mm)', () async {
    _isPdf(await PdfService.receipt(payment: seed.payment, balance: 1500, forMonths: 'Dec 2026'));
  });

  test('3-copy challans for a whole class, incl. Urdu name', () async {
    final all = await ChallanRepo.ofMonth(ymOf(Fmt.today()));
    expect(all.length, greaterThan(5));
    final data = [for (final c in all) await PdfService.challanData(c)];
    _isPdf(await PdfService.challans(data), minPages: all.length);
  });

  test('defaulters list', () async {
    final d = await ReportRepo.defaulters();
    expect(d, isNotEmpty);
    _isPdf(await PdfService.defaulters(d));
  });

  test('result cards + class result sheet', () async {
    final exam = (await ExamRepo.get(seed.examId))!;
    final cls = (await ClassRepo.get(seed.classId))!;
    final rows = await ExamRepo.results(seed.examId, seed.classId);
    final subs = await SubjectRepo.forClass(seed.classId);
    expect(rows.where((r) => r.position > 0), isNotEmpty);
    expect(rows.where((r) => r.hasMarks && !r.complete), isNotEmpty, reason: 'seed has an incomplete student');
    _isPdf(await PdfMore.resultCards(exam, cls, rows, subs), minPages: 2);
    _isPdf(await PdfMore.classResultSheet(exam, cls, rows, subs));
  });

  test('leaving + character certificates (English and Urdu names)', () async {
    for (final id in [seed.studentId, seed.urduStudentId]) {
      final s = (await StudentRepo.get(id))!;
      _isPdf(await PdfMore.leavingCertificate(s, className: 'Class 5', leavingDate: '2026-12-20', reason: 'Shifted', conduct: 'Good'));
      _isPdf(await PdfMore.characterCertificate(s, className: 'Class 5', conduct: 'Excellent', session: '2026-27'));
    }
  });

  test('ID cards (10 per A4 page, 15 students → 2 pages)', () async {
    final list = await StudentRepo.summaries();
    _isPdf(await PdfMore.idCards(list, const {}, session: '2026-27'), minPages: 2);
  });

  test('timetable', () async {
    final slots = await TimetableRepo.forClass(seed.classId);
    _isPdf(await PdfMore.timetable('Class 5 A', slots, 8));
  });

  test('salary slip', () async {
    final staff = (await StaffRepo.get(seed.staffId))!;
    final e = (await SalaryRepo.forStaff(seed.staffId)).firstWhere((x) => x.kind == 'salary');
    _isPdf(await PdfMore.salarySlip(staff, e, att: const AttSummary(present: 20, absent: 1)));
  });

  test('parent progress report (fees + attendance + result)', () async {
    for (final id in [seed.studentId, seed.urduStudentId]) {
      final s = (await StudentRepo.summary(id))!;
      _isPdf(await buildParentReport(s));
    }
  });

  test('monthly attendance register', () async {
    final cls = (await ClassRepo.get(seed.classId))!;
    final studs = await StudentRepo.summaries(classId: seed.classId);
    final today = Fmt.todayYmd();
    final data = <String, Map<String, String>>{
      for (final s in studs) s.student.id: {today: 'P', '${today.substring(0, 8)}01': 'A'},
    };
    _isPdf(await PdfMore.attendanceRegister(cls, ymOf(Fmt.today()), studs, data));
  });

  test('big batch: 300 challans in one PDF stays fast', () async {
    final one = await PdfService.challanData((await ChallanRepo.forStudent(seed.studentId)).first);
    final sw = Stopwatch()..start();
    final b = await PdfService.challans(List.filled(300, one));
    _isPdf(b, minPages: 300);
    expect(sw.elapsed.inSeconds, lessThan(60));
  });
}
