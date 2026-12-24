// Tests ke liye mushtarka: asli SQLite (ffi) aur aik chhota sa school.
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:hanna_school/db/gym_db.dart';
import 'package:hanna_school/db/school_more_repo.dart';
import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/db/user_repository.dart';
import 'package:hanna_school/models/models.dart';
import 'package:hanna_school/models/school_models.dart';
import 'package:hanna_school/services/session.dart';
import 'package:hanna_school/utils/fmt.dart';

class Seed {
  late String classId;
  late String class2Id;
  late String studentId;
  late String urduStudentId;
  late String staffId;
  late String examId;
  late Payment payment;
  late Challan challan;
}

Future<void> initTestDb(String name) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  SharedPreferences.setMockInitialValues({});
  GymDb.activeFile = '${name}_${DateTime.now().microsecondsSinceEpoch}.db';
  Session.username = 'owner';
  Session.displayName = 'Owner';
  Session.role = 'admin';
}

Future<Seed> seedSchool() async {
  final s = Seed();
  await GymSettings.set('gym_name', 'Al Huda Public School');
  await GymSettings.set('gym_phone', '0300-1234567');
  s.classId = await ClassRepo.create(const SchoolClass(id: '', name: 'Class 5', section: 'A', monthlyFee: 2500, admissionFee: 2000));
  s.class2Id = await ClassRepo.create(const SchoolClass(id: '', name: 'Nursery', monthlyFee: 1800));
  Future<String> add(String name, String father, String cls, {double dues = 0, String phone = '03001112233'}) async {
    final code = await StudentRepo.nextCode();
    return StudentRepo.create(
      Student(
        id: '',
        code: code,
        name: name,
        fatherName: father,
        rollNo: '${code.hashCode % 40}',
        phone: phone,
        classId: cls,
        admissionDate: '2026-04-01',
        transportFee: name.startsWith('A') ? 1500 : 0,
        concession: name.startsWith('B') ? 500 : 0,
        familyCode: father == 'Muhammad Akram' ? 'F-1' : '',
      ),
      openingDues: dues,
    );
  }

  s.studentId = await add('Ali Raza Khan', 'Muhammad Akram', s.classId, dues: 3000);
  s.urduStudentId = await add('عائشہ بی بی', 'محمد اکرم', s.classId);
  await add('Bilal Ahmed', 'Muhammad Akram', s.classId);
  for (var i = 0; i < 12; i++) {
    await add('Student Number $i With A Long Name', 'Father Name $i', i.isEven ? s.classId : s.class2Id);
  }
  final now = Fmt.today();
  final ym = ymOf(now);
  await ChallanRepo.generateMonthly(
      ym: ym, classIds: {s.classId, s.class2Id}, issueDate: DateTime.utc(now.year, now.month, 1), dueDate: DateTime.utc(now.year, now.month, 10));
  s.challan = (await ChallanRepo.forStudent(s.studentId)).firstWhere((c) => c.kind == 'monthly');
  s.payment = await PaymentRepo.create(studentId: s.studentId, amount: 4000, method: 'Cash', note: 'Previous, part');
  await PaymentRepo.create(studentId: s.urduStudentId, amount: 2500, method: 'JazzCash');
  await ExpenseRepo.create(const Expense(id: '', category: 'Rent', amount: 20000, date: '2026-12-01'));

  final studs = await StudentRepo.summaries(classId: s.classId);
  await AttendanceRepo.save(s.classId, Fmt.todayYmd(), {
    for (var i = 0; i < studs.length; i++) studs[i].student.id: i == 1 ? Att.absent : (i == 2 ? Att.late : Att.present),
  });

  s.staffId = await StaffRepo.create(const Staff(id: '', name: 'Miss Ayesha Siddiqa', designation: 'Teacher', subject: 'English', salary: 30000, phone: '03004445566'));
  final staff = (await StaffRepo.get(s.staffId))!;
  await SalaryRepo.advance(staff: staff, amount: 5000, method: 'Cash');
  await SalaryRepo.pay(staff: staff, ym: ym, basic: 30000, advanceCut: 2000, method: 'Cash');
  await StaffRepo.saveAttendance(Fmt.todayYmd(), {s.staffId: Att.present});

  await SubjectRepo.addDefaults(s.classId);
  final subs = await SubjectRepo.forClass(s.classId);
  s.examId = await ExamRepo.save(const Exam(id: '', name: 'Mid Term', session: '2026-27', startDate: '2026-10-01'));
  for (final sub in subs) {
    await ExamRepo.saveMarks(s.examId, sub, {
      for (var i = 0; i < studs.length; i++) studs[i].student.id: (i == 3 && sub.id == subs.first.id ? null : (40.0 + (i * 7 + sub.name.length * 3) % 60), i == 4 && sub.name == 'Urdu'),
    });
  }
  await TimetableRepo.setSlot(classId: s.classId, day: 1, period: 1, subject: 'English', teacherId: s.staffId, startTime: '8:00', endTime: '8:40', allDays: true);
  await TimetableRepo.setSlot(classId: s.classId, day: 2, period: 3, subject: 'Mathematics');
  await HomeworkRepo.add(classId: s.classId, date: Fmt.todayYmd(), subject: 'English', body: 'Learn lesson 4 and write the new words five times.');
  await EnquiryRepo.save(Enquiry(id: '', name: 'Hamza', fatherName: 'Tariq', phone: '03007778899', classWanted: 'Prep', date: Fmt.todayYmd(), followUp: Fmt.todayYmd()));
  await NoticeRepo.create(title: 'Winter holidays', body: 'School will remain closed from 22 Dec to 31 Dec.', audience: 'all');
  return s;
}
