// Har screen phone (360×740) par asli data ke saath khulti hai — koi crash / overflow (pixel kat-na) nahi.
// English aur Urdu (RTL) dono.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hanna_school/db/gym_db.dart';
import 'package:hanna_school/db/school_more_repo.dart';
import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/screens/attendance_screen.dart';
import 'package:hanna_school/screens/audit_screen.dart';
import 'package:hanna_school/screens/challans_screen.dart';
import 'package:hanna_school/screens/classes_screen.dart';
import 'package:hanna_school/screens/dashboard_screen.dart';
import 'package:hanna_school/screens/defaulters_screen.dart';
import 'package:hanna_school/screens/exams_screens.dart';
import 'package:hanna_school/screens/expenses_screen.dart';
import 'package:hanna_school/screens/fees_screen.dart';
import 'package:hanna_school/screens/home_shell.dart';
import 'package:hanna_school/screens/import_screen.dart';
import 'package:hanna_school/screens/office_screens.dart';
import 'package:hanna_school/screens/reports_screen.dart';
import 'package:hanna_school/screens/staff_screens.dart';
import 'package:hanna_school/screens/student_form_screen.dart';
import 'package:hanna_school/screens/student_profile_screen.dart';
import 'package:hanna_school/screens/students_screen.dart';
import 'package:hanna_school/screens/timetable_homework_screens.dart';
import 'package:hanna_school/theme/theme_manager.dart';
import 'package:hanna_school/utils/loc.dart';

import 'test_seed.dart';

late Seed seed;

Widget _app(Widget home, String lang) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeManager.buildTheme(),
      builder: (context, child) =>
          Directionality(textDirection: lang == 'ur' ? TextDirection.rtl : TextDirection.ltr, child: child!),
      home: home,
    );

void main() {
  setUpAll(() async {
    await initTestDb('smoke');
    seed = await seedSchool();
  });

  tearDownAll(() async => GymDb.instance.close());

  final screens = <String, Future<Widget> Function()>{
    'Dashboard': () async => const DashboardScreen(),
    'Students': () async => const StudentsScreen(),
    'Student profile': () async => StudentProfileScreen(studentId: seed.studentId),
    'Student profile (Urdu name)': () async => StudentProfileScreen(studentId: seed.urduStudentId),
    'New admission': () async => const StudentFormScreen(),
    'Edit student': () async => StudentFormScreen(student: await StudentRepo.get(seed.studentId)),
    'Fees': () async => const FeesScreen(),
    'Challans': () async => const ChallansScreen(),
    'Defaulters': () async => const DefaultersScreen(),
    'Classes': () async => const ClassesScreen(),
    'Reports': () async => const ReportsScreen(),
    'Expenses': () async => const ExpensesScreen(),
    'Attendance': () async => const AttendanceScreen(),
    'Attendance report': () async => AttendanceReportScreen(classId: seed.classId),
    'Staff': () async => const StaffScreen(),
    'Staff profile': () async => StaffProfileScreen(staffId: seed.staffId),
    'Staff form': () async => StaffFormScreen(staff: await StaffRepo.get(seed.staffId)),
    'Staff attendance': () async => const StaffAttendanceScreen(),
    'Salary sheet': () async => const SalarySheetScreen(),
    'Exams': () async => const ExamsScreen(),
    'Exam (marks/result)': () async => ExamScreen(exam: (await ExamRepo.get(seed.examId))!),
    'Subjects': () async => SubjectsScreen(classId: seed.classId),
    'Timetable': () async => const TimetableScreen(),
    'Homework': () async => const HomeworkScreen(),
    'Enquiries': () async => const EnquiriesScreen(),
    'Notices': () async => const NoticesScreen(),
    'Notice send': () async => NoticeSendScreen(notice: (await NoticeRepo.all()).first),
    'ID cards': () async => const IdCardsScreen(),
    'Import students': () async => const ImportStudentsScreen(),
    'More menu': () async => const MoreScreen(),
    'Audit log': () async => const AuditScreen(),
  };

  for (final lang in ['en', 'ur']) {
    for (final e in screens.entries) {
      testWidgets('${e.key} [$lang] opens on a phone without errors', (tester) async {
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        Loc.language.value = lang;
        await tester.runAsync(() async {
          final w = await e.value();
          await tester.pumpWidget(_app(w, lang));
          await Future<void>.delayed(const Duration(milliseconds: 700));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.byType(Scaffold), findsWidgets);
        await tester.runAsync(() async {
          await tester.pumpWidget(const SizedBox());
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
      });
    }
  }

  testWidgets('result screen shows positions after switching to Result', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Loc.language.value = 'en';
    await tester.runAsync(() async {
      await tester.pumpWidget(_app(ExamScreen(exam: (await ExamRepo.get(seed.examId))!), 'en'));
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();
    await tester.tap(find.text('Result'));
    await tester.pump();
    expect(find.text('1st'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
