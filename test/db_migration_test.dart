// Purane version (v1: sirf fees, v2: poora school, tankhwah staff table mein) se naye version par
// update: data salamat rahe, tankhwah staff_pay mein jaye, aur update se pehle backup bane.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:hanna_school/db/gym_db.dart';
import 'package:hanna_school/db/school_more_repo.dart';
import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/models/school_models.dart';
import 'package:hanna_school/services/session.dart';

const _v1Tables = {'settings', 'users', 'classes', 'students', 'challans', 'challan_items', 'payments', 'expenses', 'audit_log'};

/// Asli purani file jaisi DB: aaj ka schema bana kar jo tables us version mein nahi thin woh hata do.
/// (Purani tables ke columns kabhi nahi badle — git history mein check kiya.)
Future<String> _oldDb(int version) async {
  final file = 'hs_mig_v${version}_${DateTime.now().microsecondsSinceEpoch}.db';
  final path = p.join(await getDatabasesPath(), file);
  final db = await openDatabase(path);
  await GymDb.createSchema(db);
  final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"))
      .map((r) => r['name'] as String)
      .toList();
  for (final t in tables) {
    final keep = version == 1 ? _v1Tables.contains(t) : t != 'staff_pay';
    if (!keep) await db.execute('DROP TABLE $t');
  }
  const ts = 1700000000000;
  await db.insert('settings', {'id': 'gym_name', 'value': 'Old School', 'created_at': ts, 'updated_at': ts, 'dirty': 0});
  await db.insert('classes', {'id': 'c1', 'name': 'Class 1', 'monthly_fee': 1500, 'created_at': ts, 'updated_at': ts, 'dirty': 0});
  await db.insert('students', {
    'id': 's1', 'code': 'ST-001', 'name': 'Purana Talib', 'father_name': 'Walid', 'class_id': 'c1',
    'status': 'active', 'created_at': ts, 'updated_at': ts, 'dirty': 0,
  });
  await db.insert('challan_items', {'id': 'ci1', 'challan_id': 'ch1', 'head': 'Tuition Fee', 'amount': 1500, 'created_at': ts, 'updated_at': ts, 'dirty': 0});
  await db.insert('challans', {
    'id': 'ch1', 'student_id': 's1', 'class_id': 'c1', 'challan_no': 'CH-OLD-0001', 'kind': 'monthly', 'month': '2026-11',
    'issue_date': '2026-11-01', 'due_date': '2026-11-10', 'gross': 1500, 'total': 1500, 'status': 'active',
    'created_at': ts, 'updated_at': ts, 'dirty': 0,
  });
  await db.insert('payments', {
    'id': 'p1', 'student_id': 's1', 'challan_id': 'ch1', 'receipt_no': 'R-OLD-0001', 'amount': 1000, 'method': 'Cash',
    'paid_on': '2026-11-05', 'kind': 'payment', 'created_at': ts, 'updated_at': ts, 'dirty': 0,
  });
  if (version >= 2) {
    await db.insert('staff', {'id': 't1', 'name': 'Sir Aslam', 'salary': 25000, 'status': 'active', 'created_at': ts, 'updated_at': ts, 'dirty': 0});
    await db.insert('staff', {'id': 't2', 'name': 'Volunteer', 'salary': 0, 'status': 'active', 'created_at': ts, 'updated_at': ts, 'dirty': 0});
  }
  await db.setVersion(version);
  await db.close();
  return file;
}

Future<void> _openWith(String file) async {
  await GymDb.instance.close();
  GymDb.activeFile = file;
  await GymDb.instance.database;
}

Future<List<String>> _backups(String file) async {
  final dir = Directory(p.join(await getDatabasesPath(), 'pre_upgrade'));
  if (!dir.existsSync()) return [];
  return dir.listSync().map((e) => p.basename(e.path)).toList();
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    Session.username = 'owner';
    Session.displayName = 'Owner';
    Session.role = 'admin';
  });

  // Har test se pehle purane backups saaf (taake ginti sahi ho).
  setUp(() async {
    final dir = Directory(p.join(await getDatabasesPath(), 'pre_upgrade'));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  tearDownAll(() async => GymDb.instance.close());

  test('v2 -> v3: fee data intact, salary moved to staff_pay, staff.salary cleared, backup made', () async {
    final file = await _oldDb(2);
    await _openWith(file);
    final db = await GymDb.instance.database;

    expect(await db.getVersion(), GymDb.schemaVersion);
    // Fees data waisa hi.
    final s = await StudentRepo.get('s1');
    expect(s!.name, 'Purana Talib');
    expect(await PaymentRepo.balanceOf('s1'), 500); // 1500 challan - 1000 jama
    expect((await ChallanRepo.forStudent('s1')).single.challanNo, 'CH-OLD-0001');

    // Tankhwah staff_pay mein; staff table mein 0.
    final pay = await db.query('staff_pay');
    expect(pay.length, 1);
    expect(pay.single['id'], 't1');
    expect((pay.single['salary'] as num).toDouble(), 25000);
    expect(pay.single['dirty'], 1); // sync ho kar admin ke doosre PC par bhi pahunche
    final raw = await db.query('staff', columns: ['id', 'salary', 'dirty']);
    expect(raw.every((r) => (r['salary'] as num) == 0), isTrue);

    // App ki screen wali query (repo) se tankhwah sahi milti hai.
    expect((await StaffRepo.get('t1'))!.salary, 25000);
    expect((await StaffRepo.get('t2'))!.salary, 0);

    final b = await _backups(file);
    expect(b.where((n) => n.startsWith('hanna_school-v2-')).length, 1);
  });

  test('v1 (fees only) -> v3: all new module tables created, old data intact, app works', () async {
    final file = await _oldDb(1);
    await _openWith(file);
    final db = await GymDb.instance.database;

    expect(await db.getVersion(), GymDb.schemaVersion);
    final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((r) => r['name']).toSet();
    for (final t in ['attendance', 'staff', 'staff_pay', 'staff_attendance', 'salaries', 'subjects', 'exams', 'marks', 'timetable', 'homework', 'enquiries', 'notices']) {
      expect(tables, contains(t), reason: 'missing table $t');
    }
    expect(await PaymentRepo.balanceOf('s1'), 500);

    // Naye modules foran chalte hain.
    final id = await StaffRepo.create(const Staff(id: '', name: 'New Teacher', salary: 18000));
    expect((await StaffRepo.get(id))!.salary, 18000);
    await AttendanceRepo.save('c1', '2026-12-01', {'s1': 'P'});
    expect((await AttendanceRepo.forClassDay('c1', '2026-12-01'))['s1'], 'P');

    expect((await _backups(file)).where((n) => n.startsWith('hanna_school-v1-')).length, 1);
  });

  test('opening an up-to-date DB again makes no backup and changes nothing', () async {
    final file = await _oldDb(2);
    await _openWith(file); // upgrade (1 backup)
    final before = (await (await GymDb.instance.database).query('staff_pay')).length;
    await _openWith(file); // dobara khola — ab v3
    expect((await _backups(file)).length, 1);
    expect((await (await GymDb.instance.database).query('staff_pay')).length, before);
  });

  test('re-running the migration does not duplicate or overwrite staff_pay', () async {
    final file = await _oldDb(2);
    await _openWith(file);
    final db = await GymDb.instance.database;
    // Admin ne tankhwah badli, phir kisi wajah se version 2 par wapas (restore) aur dobara update.
    await db.update('staff_pay', {'salary': 27000}, where: 'id = ?', whereArgs: ['t1']);
    await db.update('staff', {'salary': 25000}, where: 'id = ?', whereArgs: ['t1']);
    await db.setVersion(2);
    await _openWith(file);
    final pay = await (await GymDb.instance.database).query('staff_pay');
    expect(pay.length, 1);
    expect((pay.single['salary'] as num).toDouble(), 27000); // nayi raqam purani se nahi mit-ti
  });

  test('keeps only the last 3 pre-upgrade backups', () async {
    for (var i = 0; i < 5; i++) {
      final file = await _oldDb(2);
      await _openWith(file);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final dir = Directory(p.join(await getDatabasesPath(), 'pre_upgrade'));
    expect(dir.listSync().length, 3);
  });
}
