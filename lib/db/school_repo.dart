import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/audit.dart';
import '../services/license_service.dart';
import '../services/perm.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../utils/fmt.dart';
import 'gym_db.dart';
import 'user_repository.dart';

GymDb get _db => GymDb.instance;

/// "Class 5 - A" SQL mein (c = classes).
const String _classLabel = "CASE WHEN c.section IS NULL OR c.section = '' THEN c.name ELSE c.name || ' - ' || c.section END";

/// Live challan (mitaya / mansookh nahi).
const String _liveCh = "ch.deleted = 0 AND ch.status != 'cancelled'";

String get _byUser => Session.displayName.isEmpty ? (Session.username ?? '') : Session.displayName;

/// Mahina 'yyyy-MM'.
String ymOf(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// Mahine ka pehla / aakhri din (yyyy-MM-dd).
(String, String) monthRange(String ym) {
  final d = Fmt.parseYmd('$ym-01') ?? Fmt.today();
  final last = DateTime.utc(d.year, d.month + 1, 0);
  return (Fmt.ymd(DateTime.utc(d.year, d.month, 1)), Fmt.ymd(last));
}

// =====================================================================================================
// Classes
// =====================================================================================================

class ClassRepo {
  ClassRepo._();

  static Future<List<SchoolClass>> all({bool activeOnly = false}) async {
    final r = await _db.rows(
      'SELECT c.*, (SELECT COUNT(*) FROM students s WHERE s.class_id = c.id AND s.deleted = 0 AND s.status = \'active\') '
      'AS student_count FROM classes c WHERE c.deleted = 0 ${activeOnly ? 'AND c.active = 1' : ''} '
      'ORDER BY c.sort, c.name COLLATE NOCASE, c.section COLLATE NOCASE',
    );
    return r.map(SchoolClass.fromMap).toList();
  }

  static Future<SchoolClass?> get(String id) async {
    final r = await _db.byId('classes', id);
    return r == null ? null : SchoolClass.fromMap(r);
  }

  static void _validate(SchoolClass c) {
    if (c.name.trim().isEmpty) throw ArgumentError('Enter class name');
    if (!c.monthlyFee.isFinite || c.monthlyFee < 0) throw ArgumentError('Monthly fee cannot be negative');
    if (!c.admissionFee.isFinite || c.admissionFee < 0) throw ArgumentError('Admission fee cannot be negative');
  }

  static Future<String> create(SchoolClass c) async {
    Perm.require(Perm.canEditFees || !Session.isLoggedIn, 'classes');
    _validate(c);
    return _db.insert('classes', c.toMap());
  }

  static Future<void> save(SchoolClass c) async {
    Perm.require(Perm.canEditFees, 'classes');
    _validate(c);
    final old = await get(c.id);
    await _db.update('classes', c.id, c.toMap());
    if (old != null && (old.monthlyFee - c.monthlyFee).abs() > 0.004) {
      await Audit.log('class_fee', entity: 'classes', entityId: c.id,
          summary: '${c.label}: ${Fmt.money(old.monthlyFee)} → ${Fmt.money(c.monthlyFee)}', amount: c.monthlyFee);
    }
  }

  /// Sirf tab jab is class mein koi student na ho (warna pehle students doosri class mein karein).
  static Future<void> delete(String id) async {
    Perm.require(Perm.canEditFees, 'classes');
    final n = await _db.count('SELECT COUNT(*) FROM students WHERE class_id = ? AND deleted = 0', [id]);
    if (n > 0) throw ArgumentError('This class has $n student(s). Move them to another class first.');
    await _db.softDelete('classes', id);
  }

  /// Pehli dafa: aam Pakistani school ki classes (fee 0 — baad mein bharein).
  static Future<void> seedDefaults() async {
    final n = await _db.count('SELECT COUNT(*) FROM classes WHERE deleted = 0');
    if (n > 0) return;
    const names = [
      'Playgroup', 'Nursery', 'Prep', 'Class 1', 'Class 2', 'Class 3', 'Class 4', 'Class 5',
      'Class 6', 'Class 7', 'Class 8', 'Class 9', 'Class 10',
    ];
    for (var i = 0; i < names.length; i++) {
      await _db.insert('classes', SchoolClass(id: '', name: names[i], sort: i).toMap());
    }
  }

  /// Saal ke aakhir mein: [fromId] ke sab active students [toId] mein. [toId] null = "Passed out" (school chhor gaye).
  static Future<int> promote(String fromId, String? toId) async {
    Perm.require(Perm.canManage, 'promote students');
    final from = await get(fromId);
    final to = toId == null ? null : await get(toId);
    final n = await _db.atomic((tx) async {
      final rows = await tx.rows("SELECT id FROM students WHERE class_id = ? AND deleted = 0 AND status = 'active'", [fromId]);
      for (final r in rows) {
        if (toId == null) {
          await tx.update('students', mStr(r, 'id'), {'status': 'passed', 'left_on': Fmt.todayYmd()});
        } else {
          await tx.update('students', mStr(r, 'id'), {'class_id': toId});
        }
      }
      return rows.length;
    });
    await Audit.log('promote', entity: 'classes', entityId: fromId,
        summary: '${from?.label ?? fromId} → ${to?.label ?? 'Passed out'} ($n)');
    return n;
  }
}

// =====================================================================================================
// Students
// =====================================================================================================

/// List query mein photo (bhari) nahi — sirf `has_photo`.
const String _studentCols = 's.id, s.code, s.roll_no, s.name, s.father_name, s.phone, s.phone2, s.gender, s.dob, s.b_form, '
    's.address, s.class_id, s.admission_date, s.concession, s.transport_fee, s.family_code, s.notes, s.status, s.left_on, '
    's.created_at, CASE WHEN s.photo IS NOT NULL AND length(s.photo) > 0 THEN 1 ELSE 0 END AS has_photo';

class StudentRepo {
  StudentRepo._();

  static String _summarySql(String where) => 'SELECT $_studentCols, $_classLabel AS class_label, c.sort AS class_sort, '
      '(SELECT COALESCE(SUM(ch.total), 0) FROM challans ch WHERE ch.student_id = s.id AND $_liveCh) AS billed, '
      '(SELECT COALESCE(SUM(p.amount), 0) FROM payments p WHERE p.student_id = s.id AND p.deleted = 0) AS paid, '
      "(SELECT MAX(p.paid_on) FROM payments p WHERE p.student_id = s.id AND p.deleted = 0 AND p.kind = 'payment') AS last_paid "
      'FROM students s LEFT JOIN classes c ON c.id = s.class_id WHERE s.deleted = 0 $where';

  /// [status]: active / left / passed / '' (sab). [classId] null = sab classes.
  static Future<List<StudentSummary>> summaries({String? classId, String status = 'active'}) async {
    final where = StringBuffer();
    final args = <Object?>[];
    if (classId != null) {
      where.write(' AND s.class_id = ?');
      args.add(classId);
    }
    if (status.isNotEmpty) {
      where.write(' AND s.status = ?');
      args.add(status);
    }
    final r = await _db.rows(
        '${_summarySql(where.toString())} ORDER BY c.sort, class_label COLLATE NOCASE, '
        'CAST(s.roll_no AS INTEGER), s.name COLLATE NOCASE',
        args);
    return r.map(StudentSummary.fromMap).toList();
  }

  static Future<StudentSummary?> summary(String id) async {
    final r = await _db.rows(_summarySql('AND s.id = ?'), [id]);
    return r.isEmpty ? null : StudentSummary.fromMap(r.first);
  }

  /// Admission no (poora ya sirf number), naam, walid, phone, B-form se.
  static Future<List<StudentSummary>> search(String text, {int limit = 40, bool activeOnly = false}) async {
    final t = text.trim();
    if (t.isEmpty) return [];
    final like = '%$t%';
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    // "12" likha => ADM-0012 bhi mile.
    final codeTail = digits.isEmpty ? t : (digits.length < 4 ? digits.padLeft(4, '0') : digits);
    final r = await _db.rows(
      '${_summarySql('${activeOnly ? "AND s.status = 'active' " : ''}AND (s.code = ? COLLATE NOCASE OR s.code LIKE ? OR '
          's.name LIKE ? OR s.father_name LIKE ? OR s.phone LIKE ? OR s.phone2 LIKE ? OR s.b_form LIKE ? OR s.family_code = ? COLLATE NOCASE)')} '
      'ORDER BY CASE WHEN s.code = ? COLLATE NOCASE THEN 0 ELSE 1 END, '
      "CASE WHEN s.status = 'active' THEN 0 ELSE 1 END, s.name COLLATE NOCASE LIMIT $limit",
      [t, '%-$codeTail', like, like, digits.isEmpty ? like : '%$digits%', digits.isEmpty ? like : '%$digits%', like, t, t],
    );
    return r.map(StudentSummary.fromMap).toList();
  }

  /// Ek hi family code wale (bhai behan), [exceptId] ke ilawa.
  static Future<List<StudentSummary>> siblings(String familyCode, {String? exceptId}) async {
    if (familyCode.trim().isEmpty) return [];
    final r = await _db.rows(
        '${_summarySql('AND s.family_code = ? COLLATE NOCASE AND s.id != ?')} ORDER BY s.name COLLATE NOCASE',
        [familyCode.trim(), exceptId ?? '']);
    return r.map(StudentSummary.fromMap).toList();
  }

  static Future<Student?> get(String id) async {
    final r = await _db.rows('SELECT $_studentCols FROM students s WHERE s.id = ? AND s.deleted = 0', [id]);
    return r.isEmpty ? null : Student.fromMap(r.first);
  }

  /// Base64 JPEG (ya null).
  static Future<String?> photo(String id) async {
    final r = await _db.rows('SELECT photo FROM students WHERE id = ?', [id]);
    if (r.isEmpty) return null;
    final v = r.first['photo'];
    return (v == null || '$v'.isEmpty) ? null : '$v';
  }

  static Future<void> setPhoto(String id, String? base64Jpeg) => _db.update('students', id, {'photo': base64Jpeg ?? ''});

  /// Agla admission no: ADM-0001, ADM-0002 ...
  static Future<String> nextCode() async {
    final prefix = GymSettings.studentPrefix;
    final r = await _db.rows('SELECT code FROM students WHERE code LIKE ?', ['$prefix-%']);
    var maxN = 0;
    for (final row in r) {
      final c = mStr(row, 'code');
      final n = int.tryParse(c.substring(c.lastIndexOf('-') + 1)) ?? 0;
      if (n > maxN) maxN = n;
    }
    return '$prefix-${(maxN + 1).toString().padLeft(4, '0')}';
  }

  static Future<bool> codeTaken(String code, {String? exceptId}) async {
    final n = await _db.count(
      'SELECT COUNT(*) FROM students WHERE deleted = 0 AND code = ? COLLATE NOCASE AND id != ?',
      [code.trim(), exceptId ?? ''],
    );
    return n > 0;
  }

  static void _validate(Student s) {
    if (s.name.trim().isEmpty) throw ArgumentError('Enter student name');
    if (s.code.trim().isEmpty) throw ArgumentError('Enter admission no');
    if (s.classId == null || s.classId!.isEmpty) throw ArgumentError('Choose a class');
    if (!s.concession.isFinite || s.concession < 0) throw ArgumentError('Concession cannot be negative');
    if (!s.transportFee.isFinite || s.transportFee < 0) throw ArgumentError('Transport fee cannot be negative');
  }

  /// Naya student. [admissionCharge] > 0 => admission ka challan bhi (ek hi transaction mein).
  /// [openingDues] > 0 => purana baqaya (pichle software / register se).
  static Future<String> create(Student s, {String? photo, double admissionCharge = 0, double openingDues = 0}) async {
    _validate(s);
    await checkDemoLimit(1);
    if (await codeTaken(s.code)) throw ArgumentError('Admission no ${s.code} is already used');
    final map = s.toMap();
    if (photo != null) map['photo'] = photo;
    final today = Fmt.todayYmd();
    final needed = (admissionCharge > 0 ? 1 : 0) + (openingDues > 0 ? 1 : 0);
    final nos = await ChallanRepo.reserveNumbers(needed);
    var k = 0;
    final id = await _db.atomic((tx) async {
      final sid = await tx.insert('students', map);
      if (admissionCharge > 0) {
        await ChallanRepo._insert(tx,
            studentId: sid,
            classId: s.classId,
            kind: 'admission',
            month: ymOf(Fmt.today()),
            no: nos[k++],
            issue: today,
            due: today,
            items: [('Admission fee', admissionCharge)]);
      }
      if (openingDues > 0) {
        await ChallanRepo._insert(tx,
            studentId: sid,
            classId: s.classId,
            kind: 'opening',
            month: '',
            no: nos[k++],
            issue: today,
            due: today,
            items: [('Previous balance', openingDues)],
            note: 'Previous balance');
      }
      return sid;
    });
    return id;
  }

  /// Muft demo mein [adding] naye students ki gunjaish hai? Warna saaf paigham.
  static Future<void> checkDemoLimit(int adding) async {
    if (!LicenseService.isDemo) return;
    final n = await _db.count("SELECT COUNT(*) FROM students WHERE deleted = 0 AND status = 'active'");
    if (n + adding > LicenseService.demoStudentLimit) {
      throw ArgumentError('Free demo allows ${LicenseService.demoStudentLimit} students (now $n). '
          'Activate a license (Settings › License) for unlimited students.');
    }
  }

  static Future<void> save(Student s) async {
    _validate(s);
    if (await codeTaken(s.code, exceptId: s.id)) throw ArgumentError('Admission no ${s.code} is already used');
    if (!Perm.canEditFees) {
      // Clerk naam / phone badal sakta hai, fee (concession / transport) nahi.
      final old = await get(s.id);
      if (old != null &&
          ((old.concession - s.concession).abs() > 0.004 || (old.transportFee - s.transportFee).abs() > 0.004)) {
        throw const PermissionDenied('change concession / transport fee');
      }
    }
    await _db.update('students', s.id, s.toMap());
  }

  /// active / left / passed.
  static Future<void> setStatus(String id, String status) async {
    final s = await get(id);
    await _db.update('students', id, {'status': status, 'left_on': status == 'active' ? null : Fmt.todayYmd()});
    if (status != 'active') {
      await Audit.log('student_status', entity: 'students', entityId: id, summary: '${s?.code} ${s?.name} → $status');
    }
  }

  /// Do devices par aik hi admission no (sync ke baad): code -> kitne students.
  static Future<Map<String, int>> duplicateCodes() async {
    final r = await _db.rows(
        'SELECT UPPER(code) AS c, COUNT(*) AS n FROM students WHERE deleted = 0 AND code IS NOT NULL AND code != \'\' '
        'GROUP BY UPPER(code) HAVING COUNT(*) > 1');
    return {for (final x in r) mStr(x, 'c'): mInt(x, 'n')};
  }

  /// Duplicate admission no theek: sab se purana (pehle bana) wahi rakhta hai, baqi ko naya number. Wapas: kitne badle.
  static Future<int> fixDuplicateCodes() async {
    Perm.require(Perm.canManage, 'fix admission numbers');
    final dups = await duplicateCodes();
    var changed = 0;
    for (final code in dups.keys) {
      final rows = await _db.rows(
          'SELECT id, name FROM students WHERE deleted = 0 AND UPPER(code) = ? ORDER BY created_at, id', [code]);
      for (final r in rows.skip(1)) {
        final next = await nextCode();
        await _db.update('students', mStr(r, 'id'), {'code': next});
        await Audit.log('student_code', entity: 'students', entityId: mStr(r, 'id'), summary: '${mStr(r, 'name')}: $code → $next');
        changed++;
      }
    }
    return changed;
  }

  /// Sirf ghalat entry ke liye. Jis ki fee aa chuki ho usay delete nahi — "Left" karein (purani reports na badlein).
  static Future<void> delete(String id) async {
    Perm.require(Perm.canDeleteStudent, 'delete student');
    final paid = await _db.count('SELECT COUNT(*) FROM payments WHERE student_id = ? AND deleted = 0', [id]);
    if (paid > 0) {
      throw ArgumentError('This student has $paid payment(s) in the record, so cannot be deleted '
          '(old fee reports would change). Use "Mark as left" instead.');
    }
    final s = await get(id);
    await _db.atomic((tx) async {
      final chs = await tx.rows('SELECT id FROM challans WHERE student_id = ? AND deleted = 0', [id]);
      for (final c in chs) {
        final items = await tx.rows('SELECT id FROM challan_items WHERE challan_id = ? AND deleted = 0', [mStr(c, 'id')]);
        for (final i in items) {
          await tx.update('challan_items', mStr(i, 'id'), {'deleted': 1});
        }
        await tx.update('challans', mStr(c, 'id'), {'deleted': 1});
      }
      final pays = await tx.rows('SELECT id FROM payments WHERE student_id = ? AND deleted = 0', [id]);
      for (final p in pays) {
        await tx.update('payments', mStr(p, 'id'), {'deleted': 1});
      }
      await tx.update('students', id, {'deleted': 1});
    });
    await Audit.log('student_delete', entity: 'students', entityId: id, summary: s == null ? id : '${s.code} ${s.name}');
  }

  /// Student ka khaata: challans (fee lagi) + payments (aayi), tareekh ke hisaab se, chalta baqaya.
  static Future<List<LedgerLine>> ledger(String studentId) async {
    final chs = await ChallanRepo.forStudent(studentId);
    final pays = await PaymentRepo.forStudent(studentId);
    final lines = <(String, int, LedgerLine)>[];
    for (final c in chs.where((c) => !c.cancelled)) {
      lines.add((c.issueDate, 0, LedgerLine(date: c.issueDate, title: c.title, debit: c.total, challan: c)));
    }
    for (final p in pays) {
      lines.add((
        p.paidOn,
        p.createdAt,
        LedgerLine(
          date: p.paidOn,
          title: p.isRefund ? 'Refund ${p.receiptNo}' : 'Paid ${p.receiptNo} (${p.method})',
          debit: p.isRefund ? -p.amount : 0,
          credit: p.isRefund ? 0 : p.amount,
          payment: p,
        )
      ));
    }
    // Ek hi din: pehle challan, phir payment.
    lines.sort((a, b) {
      final d = a.$1.compareTo(b.$1);
      if (d != 0) return d;
      final ka = a.$3.challan != null ? 0 : 1;
      final kb = b.$3.challan != null ? 0 : 1;
      if (ka != kb) return ka - kb;
      return a.$2.compareTo(b.$2);
    });
    var bal = 0.0;
    final out = <LedgerLine>[];
    for (final l in lines) {
      final x = l.$3;
      bal += x.debit - x.credit;
      out.add(LedgerLine(
          date: x.date, title: x.title, debit: x.debit, credit: x.credit, balance: bal, challan: x.challan, payment: x.payment));
    }
    return out.reversed.toList(); // naya upar
  }

  /// Jo challans abhi poore ada nahi (purane pehle, FIFO). Wapas: (challan, kitna baqi).
  static Future<List<(Challan, double)>> unpaidChallans(String studentId) async {
    final chs = (await ChallanRepo.forStudent(studentId)).where((c) => !c.cancelled).toList()
      ..sort((a, b) {
        // Purana baqaya (opening) hamesha sab se pehle ada hota hai.
        final o = (a.kind == 'opening' ? 0 : 1) - (b.kind == 'opening' ? 0 : 1);
        if (o != 0) return o;
        final d = a.issueDate.compareTo(b.issueDate);
        return d != 0 ? d : a.month.compareTo(b.month);
      });
    var paid = await _db.sum('SELECT COALESCE(SUM(amount), 0) FROM payments WHERE student_id = ? AND deleted = 0', [studentId]);
    final out = <(Challan, double)>[];
    for (final c in chs) {
      final use = paid >= c.total ? c.total : (paid > 0 ? paid : 0.0);
      paid -= use;
      final left = c.total - use;
      if (left > 0.5) out.add((c, left));
    }
    return out;
  }
}

// =====================================================================================================
// Challans
// =====================================================================================================

class ChallanRepo {
  ChallanRepo._();

  static const _join = 'SELECT ch.*, s.name AS student_name, s.code AS student_code, s.father_name, '
      '$_classLabel AS class_label FROM challans ch LEFT JOIN students s ON s.id = ch.student_id '
      'LEFT JOIN classes c ON c.id = ch.class_id WHERE ch.deleted = 0';

  /// Har device ka apna silsila: CH-7F3A-0001 (do devices ke number kabhi nahi takrate).
  static Future<List<String>> reserveNumbers(int count) async {
    if (count <= 0) return const [];
    final prefs = await SharedPreferences.getInstance();
    final tag = DeviceTag.current;
    final prefix = 'CH-$tag-';
    final rows = await _db.rows('SELECT challan_no FROM challans WHERE challan_no LIKE ?', ['$prefix%']);
    var maxN = prefs.getInt('challan_seq') ?? 0;
    for (final r in rows) {
      final n = int.tryParse(mStr(r, 'challan_no').substring(prefix.length)) ?? 0;
      if (n > maxN) maxN = n;
    }
    await prefs.setInt('challan_seq', maxN + count);
    return [for (var i = 1; i <= count; i++) '$prefix${(maxN + i).toString().padLeft(4, '0')}'];
  }

  /// Ek challan + us ki lines (transaction ke andar).
  static Future<String> _insert(
    GymTx tx, {
    required String studentId,
    required String? classId,
    required String kind,
    required String month,
    required String no,
    required String issue,
    required String due,
    required List<(String, double)> items,
    double discount = 0,
    double fine = 0,
    String note = '',
    String? id,
  }) async {
    final lines = items.where((e) => e.$2.abs() > 0.004).toList();
    final gross = lines.fold<double>(0, (a, e) => a + e.$2);
    final disc = discount.clamp(0, gross < 0 ? 0 : gross).toDouble();
    final chId = await tx.insert('challans', {
      if (id != null) 'id': id,
      'student_id': studentId,
      'class_id': classId,
      'kind': kind,
      'month': month,
      'challan_no': no,
      'issue_date': issue,
      'due_date': due,
      'gross': gross,
      'discount': disc,
      'fine': fine,
      'total': gross - disc + fine,
      'note': note,
      'status': 'active',
    });
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      await tx.insert('challan_items', {if (id != null) 'id': '${chId}_$i', 'challan_id': chId, 'head': l.$1, 'amount': l.$2});
    }
    return chId;
  }

  static String monthlyId(String studentId, String ym) => 'chm_${studentId}_$ym';

  static Future<Challan?> get(String id) async {
    final r = await _db.rows('$_join AND ch.id = ?', [id]);
    return r.isEmpty ? null : Challan.fromMap(r.first);
  }

  static Future<List<ChallanItem>> items(String challanId) async {
    final r = await _db.rows('SELECT * FROM challan_items WHERE challan_id = ? AND deleted = 0 ORDER BY created_at', [challanId]);
    return r.map(ChallanItem.fromMap).toList();
  }

  static Future<List<Challan>> forStudent(String studentId) async {
    final r = await _db.rows('$_join AND ch.student_id = ? ORDER BY ch.issue_date DESC, ch.month DESC, ch.created_at DESC',
        [studentId]);
    return r.map(Challan.fromMap).toList();
  }

  /// Kisi mahine ke challans (monthly + us mahine ke baqi). [classId] null = sab.
  static Future<List<Challan>> ofMonth(String ym, {String? classId, bool includeCancelled = false}) async {
    final args = <Object?>[ym];
    var where = ' AND ch.month = ?';
    if (classId != null) {
      where += ' AND ch.class_id = ?';
      args.add(classId);
    }
    if (!includeCancelled) where += " AND ch.status != 'cancelled'";
    final r = await _db.rows('$_join$where ORDER BY c.sort, class_label COLLATE NOCASE, CAST(s.roll_no AS INTEGER), s.name COLLATE NOCASE', args);
    return r.map(Challan.fromMap).toList();
  }

  /// Is mahine ke monthly challan jin students ke ban chuke (dobara na banein).
  static Future<Set<String>> _alreadyBilled(String ym) async {
    final r = await _db.rows(
        "SELECT DISTINCT student_id FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind = 'monthly' AND month = ?",
        [ym]);
    return r.map((e) => mStr(e, 'student_id')).toSet();
  }

  /// Kitne students ka is mahine ka challan banna baqi hai (preview).
  static Future<(int, int, double)> preview(String ym, Set<String> classIds, List<(String, double)> extra) async {
    final plan = await _plan(ym, classIds, extra);
    final skipped = plan.$2;
    final total = plan.$1.fold<double>(0, (a, e) => a + e.total);
    return (plan.$1.length, skipped, total);
  }

  static Future<(List<_PlannedChallan>, int)> _plan(String ym, Set<String> classIds, List<(String, double)> extra) async {
    final classes = {for (final c in await ClassRepo.all()) c.id: c};
    final done = await _alreadyBilled(ym);
    final rows = await _db.rows(
        "SELECT $_studentCols FROM students s WHERE s.deleted = 0 AND s.status = 'active' ORDER BY s.admission_date, s.code");
    final students = rows.map(Student.fromMap).where((s) => s.classId != null && classIds.contains(s.classId)).toList();
    // Sibling discount: family ka pehla bachcha poori fee, baqi ko %.
    final sibPct = GymSettings.siblingDiscountPct;
    // Poori family dekhni hai (doosri class / pehle se bane challan wale bhi ginein) — is liye pehle sab active.
    final allActive = (await _db.rows(
            "SELECT s.id, s.family_code FROM students s WHERE s.deleted = 0 AND s.status = 'active' "
            "AND s.family_code IS NOT NULL AND s.family_code != '' ORDER BY s.admission_date, s.code"))
        .toList();
    final firstOfFamily = <String, String>{};
    for (final r in allActive) {
      firstOfFamily.putIfAbsent(mStr(r, 'family_code').toUpperCase(), () => mStr(r, 'id'));
    }
    var skipped = 0;
    final out = <_PlannedChallan>[];
    for (final s in students) {
      if (done.contains(s.id)) {
        skipped++;
        continue;
      }
      final c = classes[s.classId];
      if (c == null) continue;
      final items = <(String, double)>[
        ('Tuition fee', c.monthlyFee),
        if (s.transportFee > 0) ('Transport fee', s.transportFee),
        ...extra,
      ];
      var discount = s.concession;
      final fam = s.familyCode.trim().toUpperCase();
      if (sibPct > 0 && fam.isNotEmpty) {
        final first = firstOfFamily[fam];
        if (first != null && first != s.id) discount += c.monthlyFee * sibPct / 100;
      }
      final gross = items.fold<double>(0, (a, e) => a + e.$2);
      if (gross <= 0.004) continue;
      if (discount > c.monthlyFee) discount = c.monthlyFee; // chhoot sirf tuition par
      out.add(_PlannedChallan(s, c, items, discount.roundToDouble(), gross - discount.roundToDouble()));
    }
    return (out, skipped);
  }

  /// [ym] mahine ke monthly challan [classIds] ke sab active students ke liye. [extra] = is mahine ki
  /// ezafi fees (maslan Exam fee 500) sab par. Pehle se bane wale chhor deta hai. Wapas: kitne bane.
  static Future<int> generateMonthly({
    required String ym,
    required Set<String> classIds,
    required DateTime issueDate,
    required DateTime dueDate,
    List<(String, double)> extra = const [],
  }) async {
    Perm.require(Perm.canGenerateChallans, 'generate challans');
    final plan = (await _plan(ym, classIds, extra)).$1;
    if (plan.isEmpty) return 0;
    final nos = await reserveNumbers(plan.length);
    final issue = Fmt.ymd(issueDate);
    final due = Fmt.ymd(dueDate);
    await _db.atomic((tx) async {
      // Isi beech kisi aur ne bana diye hon (do clicks) to dobara mat banao.
      final again = (await tx.rows(
              "SELECT DISTINCT student_id FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind = 'monthly' AND month = ?",
              [ym]))
          .map((e) => mStr(e, 'student_id'))
          .toSet();
      for (var i = 0; i < plan.length; i++) {
        final p = plan[i];
        if (again.contains(p.student.id)) continue;
        // Pakki id: do devices sync se pehle isi mahine ke challan banayein to bhi aik hi challan bane (double fee nahi).
        final fixed = monthlyId(p.student.id, ym);
        final used = await tx.rows('SELECT id FROM challans WHERE id = ?', [fixed]);
        await _insert(tx,
            id: used.isEmpty ? fixed : null,
            studentId: p.student.id,
            classId: p.cls.id,
            kind: 'monthly',
            month: ym,
            no: nos[i],
            issue: issue,
            due: due,
            items: p.items,
            discount: p.discount);
      }
    });
    final total = plan.fold<double>(0, (a, e) => a + e.total);
    await Audit.log('challan_generate', entity: 'challans', summary: '${Challan.monthLabel(ym)} · ${plan.length} challans',
        amount: total);
    return plan.length;
  }

  /// Ezafi fee (Exam, Annual, Books, Uniform...) chune hue students par — alag challan.
  static Future<int> addCharge({
    required List<Student> students,
    required String head,
    required double amount,
    required DateTime dueDate,
    String? ym,
  }) async {
    Perm.require(Perm.canGenerateChallans, 'add charges');
    if (head.trim().isEmpty) throw ArgumentError('Enter fee name');
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Amount must be positive');
    if (students.isEmpty) return 0;
    final nos = await reserveNumbers(students.length);
    final today = Fmt.todayYmd();
    await _db.atomic((tx) async {
      for (var i = 0; i < students.length; i++) {
        final s = students[i];
        await _insert(tx,
            studentId: s.id,
            classId: s.classId,
            kind: 'charge',
            month: ym ?? ymOf(Fmt.today()),
            no: nos[i],
            issue: today,
            due: Fmt.ymd(dueDate),
            items: [(head.trim(), amount)],
            note: head.trim());
      }
    });
    await Audit.log('challan_add', entity: 'challans', summary: '${head.trim()} × ${students.length}', amount: amount * students.length);
    return students.length;
  }

  /// Ek student ka alag challan (kai lines ke saath) — admission, purana baqaya, kitabein...
  static Future<String> createSingle({
    required Student student,
    required String kind,
    required List<(String, double)> items,
    double discount = 0,
    DateTime? dueDate,
    String note = '',
    String? ym,
  }) async {
    if (kind != 'admission') Perm.require(Perm.canGenerateChallans, 'add charges');
    final gross = items.fold<double>(0, (a, e) => a + e.$2);
    if (gross <= 0) throw ArgumentError('Enter at least one amount');
    final no = (await reserveNumbers(1)).first;
    final today = Fmt.todayYmd();
    final id = await _db.atomic((tx) => _insert(tx,
        studentId: student.id,
        classId: student.classId,
        kind: kind,
        month: kind == 'opening' ? '' : (ym ?? ymOf(Fmt.today())),
        no: no,
        issue: today,
        due: Fmt.ymd(dueDate ?? Fmt.today()),
        items: items,
        discount: discount,
        note: note));
    await Audit.log('challan_add', entity: 'challans', entityId: id, summary: '${student.code} ${student.name} · $kind', amount: gross - discount);
    return id;
  }

  static Future<void> cancel(String id, {String reason = ''}) async {
    Perm.require(Perm.canCancelChallan, 'cancel challan');
    final c = await get(id);
    if (c == null) return;
    await _db.update('challans', id, {'status': 'cancelled', 'note': reason.isEmpty ? c.note : '${c.note} [Cancelled: $reason]'.trim()});
    await Audit.log('challan_cancel', entity: 'challans', entityId: id,
        summary: '${c.challanNo} · ${c.studentCode} ${c.studentName} · ${c.title}', amount: c.total);
  }

  /// Ghalat challan ki raqam theek karna (manager): lines, chhoot, jurmana, due date.
  static Future<void> editAmounts(Challan c, Map<String, double> itemAmounts,
      {required double discount, required double fine, DateTime? dueDate}) async {
    Perm.require(Perm.canGenerateChallans, 'edit challan');
    if (c.cancelled) throw ArgumentError('Challan is cancelled');
    for (final v in [...itemAmounts.values, discount, fine]) {
      if (!v.isFinite || v < 0) throw ArgumentError('Amounts cannot be negative');
    }
    await _db.atomic((tx) async {
      final items = await tx.rows('SELECT id, amount FROM challan_items WHERE challan_id = ? AND deleted = 0', [c.id]);
      var gross = 0.0;
      for (final it in items) {
        final id = mStr(it, 'id');
        final a = itemAmounts[id] ?? mDbl(it, 'amount');
        gross += a;
        if ((a - mDbl(it, 'amount')).abs() > 0.004) await tx.update('challan_items', id, {'amount': a});
      }
      final disc = discount > gross ? gross : discount;
      await tx.update('challans', c.id, {
        'gross': gross,
        'discount': disc,
        'fine': fine,
        'total': gross - disc + fine,
        if (dueDate != null) 'due_date': Fmt.ymd(dueDate),
      });
    });
    await Audit.log('challan_edit', entity: 'challans', entityId: c.id,
        summary: '${c.challanNo} · ${c.studentCode} ${c.studentName} · ${Fmt.money(c.total)} →', amount: c.total);
  }

  /// Due date guzar gayi aur baqaya hai => late fine (har challan par ek dafa). Wapas: kitno par laga.
  static Future<int> applyLateFine(String ym, double fine) async {
    Perm.require(Perm.canGenerateChallans, 'late fine');
    if (!fine.isFinite || fine <= 0) throw ArgumentError('Set the late fine amount first');
    final today = Fmt.todayYmd();
    final list = (await ofMonth(ym)).where((c) => c.kind == 'monthly' && c.fine <= 0.004 && c.dueDate.isNotEmpty && c.dueDate.compareTo(today) < 0);
    var n = 0;
    for (final c in list) {
      final s = await StudentRepo.summary(c.studentId);
      if (s == null || s.dues <= 0.5 || !s.student.isActive) continue;
      await _db.update('challans', c.id, {'fine': fine, 'total': c.gross - c.discount + fine});
      n++;
    }
    if (n > 0) await Audit.log('fine_apply', entity: 'challans', summary: '${Challan.monthLabel(ym)} · $n challans', amount: fine * n);
    return n;
  }
}

class _PlannedChallan {
  final Student student;
  final SchoolClass cls;
  final List<(String, double)> items;
  final double discount;
  final double total;
  _PlannedChallan(this.student, this.cls, this.items, this.discount, this.total);
}

// =====================================================================================================
// Payments
// =====================================================================================================

class PaymentRepo {
  PaymentRepo._();

  static const _join = 'SELECT p.*, s.name AS student_name, s.code AS student_code, s.father_name, '
      '$_classLabel AS class_label FROM payments p LEFT JOIN students s ON s.id = p.student_id '
      // Class: jis challan ki fee thi us ki class (promote ke baad bhi purani wasooli purani class mein).
      'LEFT JOIN classes c ON c.id = COALESCE((SELECT ch.class_id FROM challans ch WHERE ch.id = p.challan_id), s.class_id) '
      'WHERE p.deleted = 0';

  /// Har device ka apna silsila: R-7F3A-0001.
  static Future<String> nextReceiptNo() async {
    final prefs = await SharedPreferences.getInstance();
    final tag = DeviceTag.current;
    final prefix = 'R-$tag-';
    final rows = await _db.rows('SELECT receipt_no FROM payments WHERE receipt_no LIKE ?', ['$prefix%']);
    var maxN = prefs.getInt('receipt_seq') ?? 0;
    for (final r in rows) {
      final n = int.tryParse(mStr(r, 'receipt_no').substring(prefix.length)) ?? 0;
      if (n > maxN) maxN = n;
    }
    await prefs.setInt('receipt_seq', maxN + 1);
    return '$prefix${(maxN + 1).toString().padLeft(4, '0')}';
  }

  /// Pichle 2 minute mein isi student ki isi raqam ki payment (double tap / do dafa save) — UI poochti hai.
  static Future<bool> recentDuplicate(String studentId, double amount) async {
    final since = GymDb.nowMs() - 2 * 60 * 1000;
    return await _db.count(
          "SELECT COUNT(*) FROM payments WHERE deleted = 0 AND kind = 'payment' AND student_id = ? AND ABS(amount - ?) < 0.5 AND created_at >= ?",
          [studentId, amount, since],
        ) >
        0;
  }

  static Future<Payment> create({
    required String studentId,
    String? challanId,
    required double amount,
    required String method,
    DateTime? date,
    String note = '',
  }) async {
    if (studentId.trim().isEmpty) throw ArgumentError('Choose a student');
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Amount must be positive');
    if (method.trim().isEmpty) throw ArgumentError('Choose a payment method');
    final receipt = await nextReceiptNo();
    final paidOn = Fmt.ymd(date ?? Fmt.today());
    final id = await _db.atomic((tx) async {
      final st = await tx.rows('SELECT id FROM students WHERE id = ? AND deleted = 0', [studentId]);
      if (st.isEmpty) throw ArgumentError('Student not found');
      return tx.insert('payments', {
        'student_id': studentId,
        'challan_id': challanId,
        'amount': amount,
        'method': method,
        'paid_on': paidOn,
        'receipt_no': receipt,
        'note': note,
        'received_by': _byUser,
        'kind': 'payment',
      });
    });
    final p = (await get(id))!;
    await Audit.log('payment', entity: 'payments', entityId: id,
        summary: '${p.receiptNo} · ${p.studentCode} ${p.studentName} · $method', amount: amount);
    return p;
  }

  /// Wapsi: alag entry (manfi raqam), asal payment wesi hi rehti hai.
  static Future<Payment> refund(Payment p, {required double amount, required String method, String reason = ''}) async {
    Perm.require(Perm.canRefund, 'refund');
    if (p.isRefund) throw ArgumentError('Cannot refund a refund');
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Refund must be a positive amount');
    final receipt = await nextReceiptNo();
    final id = await _db.atomic((tx) async {
      final done = await tx.sum(
          "SELECT COALESCE(SUM(-amount), 0) FROM payments WHERE ref_id = ? AND kind = 'refund' AND deleted = 0", [p.id]);
      final left = p.amount - done;
      if (amount > left + 0.009) throw ArgumentError('Refund must be between 1 and ${left.toStringAsFixed(0)}');
      return tx.insert('payments', {
        'student_id': p.studentId,
        'amount': -amount,
        'method': method,
        'paid_on': Fmt.todayYmd(),
        'receipt_no': receipt,
        'note': reason.isEmpty ? 'Refund of ${p.receiptNo}' : 'Refund of ${p.receiptNo}: $reason',
        'received_by': _byUser,
        'kind': 'refund',
        'ref_id': p.id,
      });
    });
    await Audit.log('refund', entity: 'payments', entityId: id,
        summary: '${p.receiptNo} · ${p.studentCode} ${p.studentName}${reason.isEmpty ? '' : ' · $reason'}', amount: amount);
    return (await get(id))!;
  }

  static Future<Payment?> get(String id) async {
    final r = await _db.rows('$_join AND p.id = ?', [id]);
    return r.isEmpty ? null : Payment.fromMap(r.first);
  }

  static Future<List<Payment>> forStudent(String studentId) async {
    final r = await _db.rows('$_join AND p.student_id = ? ORDER BY p.paid_on DESC, p.created_at DESC', [studentId]);
    return r.map(Payment.fromMap).toList();
  }

  static Future<List<Payment>> between(String fromYmd, String toYmd) async {
    final r = await _db.rows('$_join AND p.paid_on >= ? AND p.paid_on <= ? ORDER BY p.paid_on DESC, p.created_at DESC',
        [fromYmd, toYmd]);
    return r.map(Payment.fromMap).toList();
  }

  static Future<double> total(String fromYmd, String toYmd) => _db.sum(
      'SELECT COALESCE(SUM(amount), 0) FROM payments WHERE deleted = 0 AND paid_on >= ? AND paid_on <= ?', [fromYmd, toYmd]);

  static Future<void> delete(String id) async {
    final p = await get(id);
    if (p == null) return;
    Perm.require(Perm.canDeletePayment(p.paidOn), 'delete payment');
    await _db.softDelete('payments', id);
    await Audit.log('payment_delete', entity: 'payments', entityId: id,
        summary: '${p.receiptNo} · ${p.studentCode} ${p.studentName} · ${p.paidOn}', amount: p.amount);
  }

  /// Student ka kul baqaya (challans - payments). Manfi = advance.
  static Future<double> balanceOf(String studentId) async {
    final billed = await _db.sum(
        "SELECT COALESCE(SUM(total), 0) FROM challans WHERE student_id = ? AND deleted = 0 AND status != 'cancelled'", [studentId]);
    final paid = await _db.sum('SELECT COALESCE(SUM(amount), 0) FROM payments WHERE student_id = ? AND deleted = 0', [studentId]);
    return billed - paid;
  }
}

// =====================================================================================================
// Expenses
// =====================================================================================================

class ExpenseRepo {
  ExpenseRepo._();

  static const categories = <String>[
    'Teacher Salaries',
    'Staff Salaries',
    'Rent',
    'Electricity',
    'Gas / Water',
    'Stationery',
    'Books / Printing',
    'Transport / Fuel',
    'Maintenance',
    'Cleaning',
    'Events / Functions',
    'Internet / Phone',
    'Other',
  ];

  static Future<List<Expense>> between(String fromYmd, String toYmd) async {
    final r = await _db.rows(
      'SELECT * FROM expenses WHERE deleted = 0 AND date >= ? AND date <= ? ORDER BY date DESC, created_at DESC',
      [fromYmd, toYmd],
    );
    return r.map(Expense.fromMap).toList();
  }

  static Future<double> total(String fromYmd, String toYmd) => _db.sum(
      'SELECT COALESCE(SUM(amount), 0) FROM expenses WHERE deleted = 0 AND date >= ? AND date <= ?', [fromYmd, toYmd]);

  static void _validate(Expense e) {
    if (e.category.trim().isEmpty) throw ArgumentError('Choose an expense category');
    if (!e.amount.isFinite || e.amount <= 0) throw ArgumentError('Expense must be a positive valid amount');
    if (e.date.trim().isEmpty || Fmt.parseYmd(e.date) == null) throw ArgumentError('Enter a valid expense date');
    if (e.method.trim().isEmpty) throw ArgumentError('Choose a payment method');
  }

  static Future<String> create(Expense e) async {
    Perm.require(Perm.canExpenses, 'expenses');
    _validate(e);
    final id = await _db.insert('expenses', e.toMap());
    await Audit.log('expense', entity: 'expenses', entityId: id,
        summary: '${e.category}${e.note.isEmpty ? '' : ' · ${e.note}'}', amount: e.amount);
    return id;
  }

  static Future<void> save(Expense e) {
    Perm.require(Perm.canExpenses, 'expenses');
    _validate(e);
    return _db.update('expenses', e.id, e.toMap());
  }

  static Future<void> delete(String id) async {
    Perm.require(Perm.canExpenses, 'expenses');
    final r = await _db.byId('expenses', id);
    await _db.softDelete('expenses', id);
    await Audit.log('expense_delete', entity: 'expenses', entityId: id,
        summary: r == null ? id : '${mStr(r, 'category')} · ${mStr(r, 'date')}', amount: r == null ? 0 : mDbl(r, 'amount'));
  }
}

// =====================================================================================================
// Dashboard + reports
// =====================================================================================================

class DashboardStats {
  final int activeStudents;
  final int classes;
  final double today;
  final int todayReceipts;
  final double month;
  final double monthBilled;
  final double monthCollectedAgainst; // is mahine ke bill mein se kitna wasool (FIFO nahi — seedha kul)
  final double totalDues;
  final int defaulters;
  final double monthExpenses;
  final bool monthGenerated;
  final List<Payment> recent;

  const DashboardStats({
    this.activeStudents = 0,
    this.classes = 0,
    this.today = 0,
    this.todayReceipts = 0,
    this.month = 0,
    this.monthBilled = 0,
    this.monthCollectedAgainst = 0,
    this.totalDues = 0,
    this.defaulters = 0,
    this.monthExpenses = 0,
    this.monthGenerated = false,
    this.recent = const [],
  });
}

/// Defaulter: student + baqaya + kaun se mahine baqi.
class Defaulter {
  final StudentSummary s;
  final List<String> months; // 'Nov 2026', 'Dec 2026'
  const Defaulter(this.s, this.months);
}

class ReportRepo {
  ReportRepo._();

  static Future<DashboardStats> dashboard() async {
    final today = Fmt.todayYmd();
    final ym = ymOf(Fmt.today());
    final (mFrom, mTo) = monthRange(ym);
    final active = await _db.count("SELECT COUNT(*) FROM students WHERE deleted = 0 AND status = 'active'");
    final classes = await _db.count('SELECT COUNT(*) FROM classes WHERE deleted = 0 AND active = 1');
    final t = await PaymentRepo.total(today, today);
    final tr = await _db.count("SELECT COUNT(*) FROM payments WHERE deleted = 0 AND kind = 'payment' AND paid_on = ?", [today]);
    final m = await PaymentRepo.total(mFrom, mTo);
    final billed = await _db.sum(
        "SELECT COALESCE(SUM(total), 0) FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind != 'opening' AND month = ?",
        [ym]);
    final generated =
        await _db.count("SELECT COUNT(*) FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind = 'monthly' AND month = ?", [ym]) > 0;
    final bal = await _db.rows(
        'SELECT s.id, '
        "(SELECT COALESCE(SUM(ch.total), 0) FROM challans ch WHERE ch.student_id = s.id AND $_liveCh) - "
        '(SELECT COALESCE(SUM(p.amount), 0) FROM payments p WHERE p.student_id = s.id AND p.deleted = 0) AS bal '
        "FROM students s WHERE s.deleted = 0 AND s.status = 'active'");
    var dues = 0.0;
    var defaulters = 0;
    for (final r in bal) {
      final b = mDbl(r, 'bal');
      if (b > 0.5) {
        dues += b;
        defaulters++;
      }
    }
    final exp = await ExpenseRepo.total(mFrom, mTo);
    final recent = await _db.rows('${PaymentRepo._join} ORDER BY p.created_at DESC LIMIT 6');
    return DashboardStats(
      activeStudents: active,
      classes: classes,
      today: t,
      todayReceipts: tr,
      month: m,
      monthBilled: billed,
      totalDues: dues,
      defaulters: defaulters,
      monthExpenses: exp,
      monthGenerated: generated,
      recent: recent.map(Payment.fromMap).toList(),
    );
  }

  /// Baqaye wale students (sab se zyada pehle). [classId] null = sab. [includeLeft] = school chhor gaye bhi.
  static Future<List<Defaulter>> defaulters({String? classId, double minDues = 1, bool includeLeft = false}) async {
    final list = (await StudentRepo.summaries(classId: classId, status: includeLeft ? '' : 'active'))
        .where((e) => e.dues >= minDues && e.dues > 0.5)
        .toList()
      ..sort((a, b) => b.dues.compareTo(a.dues));
    if (list.isEmpty) return [];
    // Kaun se mahine baqi (FIFO: purane challan pehle ada).
    final ids = list.map((e) => e.student.id).toList();
    final byStudent = <String, List<Map<String, Object?>>>{};
    for (var i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      final r = await _db.rows(
          'SELECT student_id, kind, month, note, total, issue_date FROM challans '
          "WHERE deleted = 0 AND status != 'cancelled' AND student_id IN (${List.filled(chunk.length, '?').join(',')}) "
          "ORDER BY CASE WHEN kind = 'opening' THEN 0 ELSE 1 END, issue_date, month",
          chunk);
      for (final row in r) {
        (byStudent[mStr(row, 'student_id')] ??= []).add(row);
      }
    }
    return [
      for (final s in list)
        Defaulter(s, () {
          var paid = s.paid;
          final months = <String>[];
          for (final c in byStudent[s.student.id] ?? const <Map<String, Object?>>[]) {
            final t = mDbl(c, 'total');
            final use = paid >= t ? t : (paid > 0 ? paid : 0.0);
            paid -= use;
            if (t - use > 0.5) {
              final kind = mStr(c, 'kind');
              months.add(kind == 'monthly'
                  ? Challan.monthLabel(mStr(c, 'month'))
                  : (kind == 'opening' ? 'Previous' : (mStr(c, 'note').isEmpty ? kind : mStr(c, 'note'))));
            }
          }
          return months;
        }()),
    ];
  }

  /// [from]..[to] mein wasooli: kul, wapsi, tareeqa-wise, class-wise.
  static Future<CollectionReport> collection(String from, String to) async {
    final pays = await PaymentRepo.between(from, to);
    var gross = 0.0;
    var refunds = 0.0;
    final byMethod = <String, double>{};
    final byClass = <String, double>{};
    final byDay = <String, double>{};
    for (final p in pays) {
      if (p.isRefund) {
        refunds += -p.amount;
      } else {
        gross += p.amount;
      }
      byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
      final cl = p.className.isEmpty ? '—' : p.className;
      byClass[cl] = (byClass[cl] ?? 0) + p.amount;
      byDay[p.paidOn] = (byDay[p.paidOn] ?? 0) + p.amount;
    }
    final exp = await ExpenseRepo.between(from, to);
    final byExp = <String, double>{};
    for (final e in exp) {
      byExp[e.category] = (byExp[e.category] ?? 0) + e.amount;
    }
    final billed = await _db.sum(
        "SELECT COALESCE(SUM(total), 0) FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind != 'opening' "
        'AND issue_date >= ? AND issue_date <= ?',
        [from, to]);
    return CollectionReport(
      payments: pays,
      gross: gross,
      refunds: refunds,
      byMethod: byMethod,
      byClass: byClass,
      byDay: byDay,
      expenses: exp.fold<double>(0, (a, e) => a + e.amount),
      byExpense: byExp,
      billed: billed,
    );
  }

  /// Pichle [n] mahine: (mahina, bill, wasooli).
  static Future<List<(String, double, double)>> trend(int n) async {
    final out = <(String, double, double)>[];
    final now = Fmt.today();
    for (var i = n - 1; i >= 0; i--) {
      final d = Fmt.addMonths(DateTime.utc(now.year, now.month, 1), -i);
      final ym = ymOf(d);
      final (f, t) = monthRange(ym);
      final billed = await _db.sum(
          "SELECT COALESCE(SUM(total), 0) FROM challans WHERE deleted = 0 AND status != 'cancelled' AND kind != 'opening' AND month = ?",
          [ym]);
      final got = await PaymentRepo.total(f, t);
      out.add((ym, billed, got));
    }
    return out;
  }

  /// Class-wise: students, is mahine ka bill, kul baqaya.
  static Future<List<(String, int, double, double)>> classSummary(String ym) async {
    final classes = await ClassRepo.all();
    final out = <(String, int, double, double)>[];
    for (final c in classes) {
      final billed = await _db.sum(
          "SELECT COALESCE(SUM(total), 0) FROM challans WHERE deleted = 0 AND status != 'cancelled' AND class_id = ? AND month = ? AND kind != 'opening'",
          [c.id, ym]);
      final sums = await StudentRepo.summaries(classId: c.id);
      final dues = sums.fold<double>(0, (a, e) => a + e.dues);
      out.add((c.label, c.studentCount, billed, dues));
    }
    return out;
  }
}

class CollectionReport {
  final List<Payment> payments;
  final double gross;
  final double refunds;
  final Map<String, double> byMethod;
  final Map<String, double> byClass;
  final Map<String, double> byDay;
  final double expenses;
  final Map<String, double> byExpense;
  final double billed;

  const CollectionReport({
    required this.payments,
    required this.gross,
    required this.refunds,
    required this.byMethod,
    required this.byClass,
    required this.byDay,
    required this.expenses,
    required this.byExpense,
    required this.billed,
  });

  double get net => gross - refunds;
  double get profit => net - expenses;
}
