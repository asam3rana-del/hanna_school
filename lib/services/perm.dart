import '../utils/fmt.dart';
import 'session.dart';

/// Staff ki ijazatein (ek jagah). Roles: admin (owner), manager, reception.
///
///  * Reception (clerk): students, fees lena, challan print. Delete / refund / report / kharche NAHI.
///  * Manager: upar sab + challan banana, refund, kharche, classes; delete sirf AAJ ki entry ka.
///  * Owner (admin): sab kuch, purani entries bhi; staff, cloud, license, audit log.
///
/// Screens button chhupati hain; GymDb/GymTx write gates bhi normal app write paths rokte hain.
class Perm {
  Perm._();

  static bool get isOwner => Session.isAdmin;
  static bool get canManage => Session.canManage;

  static bool _todayOrOwner(String ymd) => Session.isAdmin || (Session.isManager && ymd == Fmt.ymd(Fmt.today()));

  /// Fee / payment mitana: owner hamesha, manager sirf aaj ki.
  static bool canDeletePayment(String paidOn) => _todayOrOwner(paidOn);

  static bool get canRefund => canManage;
  static bool get canDeleteStudent => canManage;
  static bool get canGenerateChallans => canManage;
  static bool get canCancelChallan => canManage;
  static bool get canEditFees => canManage;
  static bool get canExpenses => canManage;
  static bool get canReports => canManage;
  static bool get canStaff => canManage;
  static bool get canSalary => canManage;
  static bool get canExams => canManage;
  static bool get canTimetable => canManage;
  static bool get canNotices => canManage;
  static bool get canSeeAudit => Session.isAdmin;

  /// Central write gate used by GymDb and GymTx. UI visibility is not a security boundary.
  /// This protects normal application code paths; it is not a substitute for server-side
  /// authorization against a modified/rooted client.
  static void authorizeWrite(String table, String operation, Map<String, Object?> values) {
    final insert = operation == 'insert';

    // Audit is append-only for every role, including the owner.
    if (table == 'audit_log') {
      if (insert) return;
      throw const PermissionDenied('modify audit history');
    }
    if (!Session.isLoggedIn) throw const PermissionDenied('login required');
    if (Session.isAdmin) return;

    if (Session.isManager) {
      if (table == 'users' || table == 'settings') {
        throw PermissionDenied('manage $table');
      }
      return;
    }

    // Reception: roz ka front desk kaam — student daakhla, fee wasooli, admission challan.
    // Teacher / clerk: haazri, homework, marks, enquiry bhi.
    const receptionInsert = <String>{
      'students', 'payments', 'challans', 'challan_items', 'attendance', 'homework', 'marks', 'enquiries',
    };
    const receptionUpdate = <String>{'students', 'attendance', 'homework', 'marks', 'enquiries'};

    if (insert && receptionInsert.contains(table)) {
      if (table == 'payments' && (values['kind'] ?? 'payment') != 'payment') {
        throw const PermissionDenied('issue a refund');
      }
      return;
    }

    if (!insert && receptionUpdate.contains(table)) {
      if (values['deleted'] == 1 || values['deleted'] == true) {
        throw PermissionDenied('delete $table');
      }
      return;
    }

    throw PermissionDenied('$operation $table');
  }

  static void require(bool ok, [String what = '']) {
    if (!ok) throw PermissionDenied(what);
  }
}

class PermissionDenied implements Exception {
  final String what;
  const PermissionDenied([this.what = '']);

  @override
  String toString() => 'Permission denied${what.isEmpty ? '' : ': $what'} (ask the owner)';
}
