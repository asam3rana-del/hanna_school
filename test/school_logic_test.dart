import 'package:flutter_test/flutter_test.dart';

import 'package:hanna_school/db/school_repo.dart';
import 'package:hanna_school/models/models.dart';
import 'package:hanna_school/services/messaging.dart';
import 'package:hanna_school/services/perm.dart';
import 'package:hanna_school/services/session.dart';

void main() {
  group('models', () {
    test('class label with and without section', () {
      expect(const SchoolClass(id: 'a', name: 'Class 5').label, 'Class 5');
      expect(const SchoolClass(id: 'a', name: 'Class 5', section: 'B').label, 'Class 5 - B');
    });

    test('student summary: dues, advance, clear', () {
      StudentSummary s(double billed, double paid) =>
          StudentSummary(student: const Student(id: 's', code: 'ADM-0001', name: 'Ali'), billed: billed, paid: paid);
      expect(s(5000, 3000).dues, 2000);
      expect(s(5000, 3000).advance, 0);
      expect(s(3000, 5000).advance, 2000);
      expect(s(3000, 5000).dues, 0);
      expect(s(3000, 3000).dues, 0);
      expect(s(3000, 3000).advance, 0);
    });

    test('challan titles', () {
      const base = Challan(id: 'c', studentId: 's', issueDate: '2026-12-01', dueDate: '2026-12-10');
      const monthly = Challan(id: 'c', studentId: 's', issueDate: '2026-12-01', dueDate: '2026-12-10', month: '2026-12');
      expect(monthly.title, 'Dec 2026 fee');
      expect(const Challan(id: 'c', studentId: 's', issueDate: '', dueDate: '', kind: 'opening').title, 'Previous balance');
      expect(const Challan(id: 'c', studentId: 's', issueDate: '', dueDate: '', kind: 'charge', note: 'Exam fee').title, 'Exam fee');
      expect(base.cancelled, isFalse);
    });

    test('student map round trip keeps fee fields', () {
      final s = Student.fromMap({
        'id': 's1',
        'code': 'ADM-0007',
        'name': 'Ayesha',
        'class_id': 'c1',
        'concession': 500,
        'transport_fee': 1500,
        'family_code': 'f-1234567',
        'photo': 'abc',
      });
      expect(s.hasPhoto, isTrue);
      final m = s.toMap();
      expect(m['concession'], 500.0);
      expect(m['transport_fee'], 1500.0);
      expect(m['family_code'], 'F-1234567');
      expect(m.containsKey('photo'), isFalse);
    });
  });

  group('dates', () {
    test('month range and ym', () {
      expect(monthRange('2026-02'), ('2026-02-01', '2026-02-28'));
      expect(monthRange('2028-02'), ('2028-02-01', '2028-02-29'));
      expect(monthRange('2026-12'), ('2026-12-01', '2026-12-31'));
      expect(ymOf(DateTime.utc(2026, 3, 9)), '2026-03');
    });
  });

  group('messages', () {
    test('fee reminder fills the template', () {
      final s = StudentSummary(
        student: const Student(id: 's', code: 'ADM-0001', name: 'Ali', fatherName: 'Hameed'),
        className: 'Class 3',
        billed: 6000,
        paid: 2000,
      );
      final t = Messaging.reminderText(s, months: ['Nov 2026', 'Dec 2026']);
      expect(t, contains('Ali'));
      expect(t, contains('Class 3'));
      expect(t, contains('4,000'));
      expect(t, contains('Nov 2026, Dec 2026'));
    });
  });

  group('permissions', () {
    tearDown(() {
      Session.username = null;
      Session.role = 'reception';
    });

    test('reception: admit student and take fee, but no refund, classes or expenses', () {
      Session.username = 'clerk';
      Session.role = 'reception';
      expect(() => Perm.authorizeWrite('students', 'insert', {}), returnsNormally);
      expect(() => Perm.authorizeWrite('payments', 'insert', {'kind': 'payment'}), returnsNormally);
      expect(() => Perm.authorizeWrite('challans', 'insert', {'kind': 'admission'}), returnsNormally);
      expect(() => Perm.authorizeWrite('payments', 'insert', {'kind': 'refund'}), throwsA(isA<PermissionDenied>()));
      expect(() => Perm.authorizeWrite('classes', 'update', {'monthly_fee': 100}), throwsA(isA<PermissionDenied>()));
      expect(() => Perm.authorizeWrite('expenses', 'insert', {'amount': 10}), throwsA(isA<PermissionDenied>()));
      expect(() => Perm.authorizeWrite('students', 'update', {'deleted': 1}), throwsA(isA<PermissionDenied>()));
      expect(() => Perm.authorizeWrite('payments', 'update', {'amount': 1}), throwsA(isA<PermissionDenied>()));
    });

    test('manager: classes and challans yes, settings and users no', () {
      Session.username = 'mgr';
      Session.role = 'manager';
      expect(() => Perm.authorizeWrite('classes', 'update', {'monthly_fee': 100}), returnsNormally);
      expect(() => Perm.authorizeWrite('challans', 'update', {'status': 'cancelled'}), returnsNormally);
      expect(() => Perm.authorizeWrite('settings', 'update', {'value': 'x'}), throwsA(isA<PermissionDenied>()));
      expect(() => Perm.authorizeWrite('users', 'insert', {'role': 'admin'}), throwsA(isA<PermissionDenied>()));
    });

    test('nobody can edit the audit log', () {
      Session.username = 'owner';
      Session.role = 'admin';
      expect(() => Perm.authorizeWrite('audit_log', 'insert', {}), returnsNormally);
      expect(() => Perm.authorizeWrite('audit_log', 'update', {}), throwsA(isA<PermissionDenied>()));
    });
  });
}
