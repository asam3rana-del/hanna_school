import '../db/gym_db.dart';
import '../utils/fmt.dart';

/// Class (jamaat) + us ki monthly fee. Section khali ho sakta hai.
class SchoolClass {
  final String id;
  final String name;
  final String section;
  final double monthlyFee;
  final double admissionFee;
  final int sort;
  final bool active;
  final int studentCount;

  const SchoolClass({
    required this.id,
    required this.name,
    this.section = '',
    this.monthlyFee = 0,
    this.admissionFee = 0,
    this.sort = 0,
    this.active = true,
    this.studentCount = 0,
  });

  /// "Class 5 - A" / "Nursery".
  String get label => section.trim().isEmpty ? name : '$name - ${section.trim()}';

  factory SchoolClass.fromMap(Map<String, Object?> m) => SchoolClass(
        id: mStr(m, 'id'),
        name: mStr(m, 'name'),
        section: mStr(m, 'section'),
        monthlyFee: mDbl(m, 'monthly_fee'),
        admissionFee: mDbl(m, 'admission_fee'),
        sort: mInt(m, 'sort'),
        active: m['active'] == null ? true : mBool(m, 'active'),
        studentCount: mInt(m, 'student_count'),
      );

  Map<String, Object?> toMap() => {
        'name': name.trim(),
        'section': section.trim(),
        'monthly_fee': monthlyFee,
        'admission_fee': admissionFee,
        'sort': sort,
        'active': active ? 1 : 0,
      };

  SchoolClass copyWith({String? name, String? section, double? monthlyFee, double? admissionFee, int? sort, bool? active}) =>
      SchoolClass(
        id: id,
        name: name ?? this.name,
        section: section ?? this.section,
        monthlyFee: monthlyFee ?? this.monthlyFee,
        admissionFee: admissionFee ?? this.admissionFee,
        sort: sort ?? this.sort,
        active: active ?? this.active,
        studentCount: studentCount,
      );
}

/// Student. [concession] = har mahine fee mein se kitni chhoot (raqam). [transportFee] = van / bus fee.
class Student {
  final String id;
  final String code; // admission no (ADM-0001)
  final String rollNo;
  final String name;
  final String fatherName;
  final String phone;
  final String phone2;
  final String gender; // male / female / ''
  final String? dob;
  final String bForm;
  final String address;
  final String? classId;
  final String? admissionDate;
  final double concession;
  final double transportFee;
  final String familyCode; // bhai behan ek hi family code
  final String notes;
  final String status; // active / left / passed
  final String? leftOn;
  final bool hasPhoto;

  const Student({
    required this.id,
    required this.code,
    required this.name,
    this.rollNo = '',
    this.fatherName = '',
    this.phone = '',
    this.phone2 = '',
    this.gender = '',
    this.dob,
    this.bForm = '',
    this.address = '',
    this.classId,
    this.admissionDate,
    this.concession = 0,
    this.transportFee = 0,
    this.familyCode = '',
    this.notes = '',
    this.status = 'active',
    this.leftOn,
    this.hasPhoto = false,
  });

  bool get isActive => status == 'active';

  factory Student.fromMap(Map<String, Object?> m) => Student(
        id: mStr(m, 'id'),
        code: mStr(m, 'code'),
        rollNo: mStr(m, 'roll_no'),
        name: mStr(m, 'name'),
        fatherName: mStr(m, 'father_name'),
        phone: mStr(m, 'phone'),
        phone2: mStr(m, 'phone2'),
        gender: mStr(m, 'gender'),
        dob: mStrN(m, 'dob'),
        bForm: mStr(m, 'b_form'),
        address: mStr(m, 'address'),
        classId: mStrN(m, 'class_id'),
        admissionDate: mStrN(m, 'admission_date'),
        concession: mDbl(m, 'concession'),
        transportFee: mDbl(m, 'transport_fee'),
        familyCode: mStr(m, 'family_code'),
        notes: mStr(m, 'notes'),
        status: mStr(m, 'status').isEmpty ? 'active' : mStr(m, 'status'),
        leftOn: mStrN(m, 'left_on'),
        hasPhoto: m.containsKey('has_photo') ? mBool(m, 'has_photo') : mStr(m, 'photo').isNotEmpty,
      );

  /// Photo alag se save hoti hai (StudentRepo.setPhoto) — yahan shamil nahi.
  Map<String, Object?> toMap() => {
        'code': code,
        'roll_no': rollNo.trim(),
        'name': name.trim(),
        'father_name': fatherName.trim(),
        'phone': phone.trim(),
        'phone2': phone2.trim(),
        'gender': gender,
        'dob': dob,
        'b_form': bForm.trim(),
        'address': address.trim(),
        'class_id': classId,
        'admission_date': admissionDate,
        'concession': concession,
        'transport_fee': transportFee,
        'family_code': familyCode.trim().toUpperCase(),
        'notes': notes.trim(),
        'status': status,
        'left_on': leftOn,
      };
}

/// List / defaulters ke liye: student + class + hisaab.
class StudentSummary {
  final Student student;
  final String className;
  final double billed;
  final double paid;
  final String? lastPaidOn;
  final int unpaidMonths;

  const StudentSummary({
    required this.student,
    this.className = '',
    this.billed = 0,
    this.paid = 0,
    this.lastPaidOn,
    this.unpaidMonths = 0,
  });

  /// Musbat = baqaya; manfi = advance.
  double get balance => billed - paid;
  double get dues => balance > 0.5 ? balance : 0;
  double get advance => balance < -0.5 ? -balance : 0;

  factory StudentSummary.fromMap(Map<String, Object?> m) => StudentSummary(
        student: Student.fromMap(m),
        className: mStr(m, 'class_label'),
        billed: mDbl(m, 'billed'),
        paid: mDbl(m, 'paid'),
        lastPaidOn: mStrN(m, 'last_paid'),
        unpaidMonths: mInt(m, 'unpaid_months'),
      );
}

/// Fee challan (bill). kind: monthly / charge (exam, annual…) / admission / opening (purana baqaya).
class Challan {
  final String id;
  final String studentId;
  final String? classId;
  final String kind;
  final String month; // yyyy-MM ('' = mahina nahi)
  final String challanNo;
  final String issueDate;
  final String dueDate;
  final double gross; // items ka jor
  final double discount;
  final double fine;
  final double total; // gross - discount + fine
  final String note;
  final String status; // active / cancelled
  // joins
  final String studentName;
  final String studentCode;
  final String fatherName;
  final String className;

  const Challan({
    required this.id,
    required this.studentId,
    this.classId,
    this.kind = 'monthly',
    this.month = '',
    this.challanNo = '',
    required this.issueDate,
    required this.dueDate,
    this.gross = 0,
    this.discount = 0,
    this.fine = 0,
    this.total = 0,
    this.note = '',
    this.status = 'active',
    this.studentName = '',
    this.studentCode = '',
    this.fatherName = '',
    this.className = '',
  });

  bool get cancelled => status == 'cancelled';

  /// "Dec 2026 fee" / "Exam fee" / "Admission".
  String get title {
    switch (kind) {
      case 'monthly':
        return '${monthLabel(month)} fee';
      case 'admission':
        return 'Admission';
      case 'opening':
        return 'Previous balance';
      default:
        return note.isEmpty ? 'Charges' : note;
    }
  }

  static String monthLabel(String ym) {
    final d = Fmt.parseYmd('$ym-01');
    return d == null ? ym : Fmt.monthLabel(d);
  }

  factory Challan.fromMap(Map<String, Object?> m) => Challan(
        id: mStr(m, 'id'),
        studentId: mStr(m, 'student_id'),
        classId: mStrN(m, 'class_id'),
        kind: mStr(m, 'kind').isEmpty ? 'monthly' : mStr(m, 'kind'),
        month: mStr(m, 'month'),
        challanNo: mStr(m, 'challan_no'),
        issueDate: mStr(m, 'issue_date'),
        dueDate: mStr(m, 'due_date'),
        gross: mDbl(m, 'gross'),
        discount: mDbl(m, 'discount'),
        fine: mDbl(m, 'fine'),
        total: mDbl(m, 'total'),
        note: mStr(m, 'note'),
        status: mStr(m, 'status').isEmpty ? 'active' : mStr(m, 'status'),
        studentName: mStr(m, 'student_name'),
        studentCode: mStr(m, 'student_code'),
        fatherName: mStr(m, 'father_name'),
        className: mStr(m, 'class_label'),
      );
}

class ChallanItem {
  final String id;
  final String challanId;
  final String head;
  final double amount;

  const ChallanItem({required this.id, required this.challanId, required this.head, required this.amount});

  factory ChallanItem.fromMap(Map<String, Object?> m) =>
      ChallanItem(id: mStr(m, 'id'), challanId: mStr(m, 'challan_id'), head: mStr(m, 'head'), amount: mDbl(m, 'amount'));
}

/// Fee wasooli (kind = payment) ya wapsi (kind = refund — raqam MANFI, [refId] = asal payment).
class Payment {
  final String id;
  final String studentId;
  final String? challanId;
  final double amount;
  final String method;
  final String paidOn;
  final String receiptNo;
  final String note;
  final String receivedBy;
  final String kind;
  final String? refId;
  final int createdAt;
  // joins
  final String studentName;
  final String studentCode;
  final String fatherName;
  final String className;

  const Payment({
    required this.id,
    required this.studentId,
    this.challanId,
    required this.amount,
    this.method = 'Cash',
    required this.paidOn,
    this.receiptNo = '',
    this.note = '',
    this.receivedBy = '',
    this.kind = 'payment',
    this.refId,
    this.createdAt = 0,
    this.studentName = '',
    this.studentCode = '',
    this.fatherName = '',
    this.className = '',
  });

  bool get isRefund => kind == 'refund';

  /// Dikhane ke liye musbat raqam.
  double get abs => amount.abs();

  factory Payment.fromMap(Map<String, Object?> m) => Payment(
        id: mStr(m, 'id'),
        studentId: mStr(m, 'student_id'),
        challanId: mStrN(m, 'challan_id'),
        amount: mDbl(m, 'amount'),
        method: mStr(m, 'method').isEmpty ? 'Cash' : mStr(m, 'method'),
        paidOn: mStr(m, 'paid_on'),
        receiptNo: mStr(m, 'receipt_no'),
        note: mStr(m, 'note'),
        receivedBy: mStr(m, 'received_by'),
        kind: mStr(m, 'kind').isEmpty ? 'payment' : mStr(m, 'kind'),
        refId: mStrN(m, 'ref_id'),
        createdAt: mInt(m, 'created_at'),
        studentName: mStr(m, 'student_name'),
        studentCode: mStr(m, 'student_code'),
        fatherName: mStr(m, 'father_name'),
        className: mStr(m, 'class_label'),
      );
}

/// Student ke khaate ki ek line (challan ya payment), tareekh ke hisaab se.
class LedgerLine {
  final String date;
  final String title;
  final double debit; // fee lagi
  final double credit; // paise aaye
  final double balance;
  final Challan? challan;
  final Payment? payment;

  const LedgerLine({
    required this.date,
    required this.title,
    this.debit = 0,
    this.credit = 0,
    this.balance = 0,
    this.challan,
    this.payment,
  });
}

class Expense {
  final String id;
  final String category;
  final double amount;
  final String date;
  final String note;
  final String paidTo;
  final String method;

  const Expense({
    required this.id,
    required this.category,
    required this.amount,
    required this.date,
    this.note = '',
    this.paidTo = '',
    this.method = 'Cash',
  });

  factory Expense.fromMap(Map<String, Object?> m) => Expense(
        id: mStr(m, 'id'),
        category: mStr(m, 'category'),
        amount: mDbl(m, 'amount'),
        date: mStr(m, 'date'),
        note: mStr(m, 'note'),
        paidTo: mStr(m, 'paid_to'),
        method: mStr(m, 'method').isEmpty ? 'Cash' : mStr(m, 'method'),
      );

  Map<String, Object?> toMap() => {
        'category': category,
        'amount': amount,
        'date': date,
        'note': note,
        'paid_to': paidTo,
        'method': method,
      };
}

class AppUser {
  final String id;
  final String username;
  final String displayName;
  final String passwordHash;
  final String role; // admin / manager / reception
  final bool active;

  const AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.passwordHash,
    required this.role,
    this.active = true,
  });

  factory AppUser.fromMap(Map<String, Object?> m) => AppUser(
        id: mStr(m, 'id'),
        username: mStr(m, 'username'),
        displayName: mStr(m, 'display_name'),
        passwordHash: mStr(m, 'password_hash'),
        role: mStr(m, 'role').isEmpty ? 'reception' : mStr(m, 'role'),
        active: mBool(m, 'active'),
      );
}
