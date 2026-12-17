import '../db/gym_db.dart';
import '../utils/loc.dart';

/// Haazri ke nishan: P haazir, A ghair-haazir, L der se, V chhutti (leave).
class Att {
  Att._();
  static const present = 'P';
  static const absent = 'A';
  static const late = 'L';
  static const leave = 'V';
  static const all = [present, absent, late, leave];

  static String label(String s) => switch (s) {
        absent => Loc.t('Absent', 'غیر حاضر'),
        late => Loc.t('Late', 'دیر'),
        leave => Loc.t('Leave', 'چھٹی'),
        _ => Loc.t('Present', 'حاضر'),
      };

  static String short(String s) => switch (s) {
        absent => 'A',
        late => 'L',
        leave => 'Lv',
        _ => 'P',
      };

  /// Haazir mein shumar (late bhi haazir hai).
  static bool counts(String s) => s == present || s == late;
}

/// Kisi ki mahana / muddat ki haazri ka khulasa.
class AttSummary {
  final int present;
  final int absent;
  final int late;
  final int leave;
  const AttSummary({this.present = 0, this.absent = 0, this.late = 0, this.leave = 0});

  int get days => present + absent + late + leave;
  int get attended => present + late;
  double get pct => days == 0 ? 0 : attended * 100 / days;

  AttSummary add(String s) => AttSummary(
        present: present + (s == Att.present ? 1 : 0),
        absent: absent + (s == Att.absent ? 1 : 0),
        late: late + (s == Att.late ? 1 : 0),
        leave: leave + (s == Att.leave ? 1 : 0),
      );
}

class Staff {
  final String id;
  final String code;
  final String name;
  final String fatherName;
  final String designation;
  final String subject;
  final String phone;
  final String cnic;
  final String address;
  final String qualification;
  final String? joinDate;
  final double salary;
  final String? classId; // class teacher
  final String status; // active / left
  final String? leftOn;
  final String notes;
  final bool hasPhoto;

  const Staff({
    required this.id,
    required this.name,
    this.code = '',
    this.fatherName = '',
    this.designation = 'Teacher',
    this.subject = '',
    this.phone = '',
    this.cnic = '',
    this.address = '',
    this.qualification = '',
    this.joinDate,
    this.salary = 0,
    this.classId,
    this.status = 'active',
    this.leftOn,
    this.notes = '',
    this.hasPhoto = false,
  });

  bool get isActive => status == 'active';

  factory Staff.fromMap(Map<String, Object?> m) => Staff(
        id: mStr(m, 'id'),
        code: mStr(m, 'code'),
        name: mStr(m, 'name'),
        fatherName: mStr(m, 'father_name'),
        designation: mStr(m, 'designation'),
        subject: mStr(m, 'subject'),
        phone: mStr(m, 'phone'),
        cnic: mStr(m, 'cnic'),
        address: mStr(m, 'address'),
        qualification: mStr(m, 'qualification'),
        joinDate: mStrN(m, 'join_date'),
        salary: mDbl(m, 'salary'),
        classId: mStrN(m, 'class_id'),
        status: mStr(m, 'status').isEmpty ? 'active' : mStr(m, 'status'),
        leftOn: mStrN(m, 'left_on'),
        notes: mStr(m, 'notes'),
        hasPhoto: m.containsKey('has_photo') ? mBool(m, 'has_photo') : mStr(m, 'photo').isNotEmpty,
      );

  Map<String, Object?> toMap() => {
        'code': code.trim(),
        'name': name.trim(),
        'father_name': fatherName.trim(),
        'designation': designation.trim(),
        'subject': subject.trim(),
        'phone': phone.trim(),
        'cnic': cnic.trim(),
        'address': address.trim(),
        'qualification': qualification.trim(),
        'join_date': joinDate,
        'salary': salary,
        'class_id': classId,
        'status': status,
        'left_on': leftOn,
        'notes': notes.trim(),
      };
}

/// Tankhwah (kind = salary) ya peshgi / advance (kind = advance).
class SalaryEntry {
  final String id;
  final String staffId;
  final String kind;
  final String month; // yyyy-MM
  final double basic;
  final double allowance;
  final double deduction;
  final double advanceCut;
  final double net;
  final String paidOn;
  final String method;
  final String note;
  final String staffName;
  final String designation;

  const SalaryEntry({
    required this.id,
    required this.staffId,
    this.kind = 'salary',
    this.month = '',
    this.basic = 0,
    this.allowance = 0,
    this.deduction = 0,
    this.advanceCut = 0,
    this.net = 0,
    required this.paidOn,
    this.method = 'Cash',
    this.note = '',
    this.staffName = '',
    this.designation = '',
  });

  bool get isAdvance => kind == 'advance';

  factory SalaryEntry.fromMap(Map<String, Object?> m) => SalaryEntry(
        id: mStr(m, 'id'),
        staffId: mStr(m, 'staff_id'),
        kind: mStr(m, 'kind').isEmpty ? 'salary' : mStr(m, 'kind'),
        month: mStr(m, 'month'),
        basic: mDbl(m, 'basic'),
        allowance: mDbl(m, 'allowance'),
        deduction: mDbl(m, 'deduction'),
        advanceCut: mDbl(m, 'advance_cut'),
        net: mDbl(m, 'net'),
        paidOn: mStr(m, 'paid_on'),
        method: mStr(m, 'method').isEmpty ? 'Cash' : mStr(m, 'method'),
        note: mStr(m, 'note'),
        staffName: mStr(m, 'staff_name'),
        designation: mStr(m, 'designation'),
      );
}

class Subject {
  final String id;
  final String classId;
  final String name;
  final double totalMarks;
  final int sort;
  final String? teacherId;

  const Subject({required this.id, required this.classId, required this.name, this.totalMarks = 100, this.sort = 0, this.teacherId});

  factory Subject.fromMap(Map<String, Object?> m) => Subject(
        id: mStr(m, 'id'),
        classId: mStr(m, 'class_id'),
        name: mStr(m, 'name'),
        totalMarks: m['total_marks'] == null ? 100 : mDbl(m, 'total_marks'),
        sort: mInt(m, 'sort'),
        teacherId: mStrN(m, 'teacher_id'),
      );

  Map<String, Object?> toMap() =>
      {'class_id': classId, 'name': name.trim(), 'total_marks': totalMarks, 'sort': sort, 'teacher_id': teacherId};
}

class Exam {
  final String id;
  final String name;
  final String session;
  final String? startDate;
  final String note;
  final String status; // open / closed

  const Exam({required this.id, required this.name, this.session = '', this.startDate, this.note = '', this.status = 'open'});

  factory Exam.fromMap(Map<String, Object?> m) => Exam(
        id: mStr(m, 'id'),
        name: mStr(m, 'name'),
        session: mStr(m, 'session'),
        startDate: mStrN(m, 'start_date'),
        note: mStr(m, 'note'),
        status: mStr(m, 'status').isEmpty ? 'open' : mStr(m, 'status'),
      );

  Map<String, Object?> toMap() => {'name': name.trim(), 'session': session.trim(), 'start_date': startDate, 'note': note, 'status': status};
}

class Mark {
  final String id;
  final String examId;
  final String studentId;
  final String subjectId;
  final double total;
  final double obtained;
  final bool absent;

  const Mark({
    required this.id,
    required this.examId,
    required this.studentId,
    required this.subjectId,
    this.total = 100,
    this.obtained = 0,
    this.absent = false,
  });

  factory Mark.fromMap(Map<String, Object?> m) => Mark(
        id: mStr(m, 'id'),
        examId: mStr(m, 'exam_id'),
        studentId: mStr(m, 'student_id'),
        subjectId: mStr(m, 'subject_id'),
        total: mDbl(m, 'total'),
        obtained: mDbl(m, 'obtained'),
        absent: mBool(m, 'absent'),
      );
}

/// Aik student ka aik exam mein natija.
class ResultRow {
  final String studentId;
  final String name;
  final String code;
  final String rollNo;
  final String fatherName;
  final Map<String, Mark> marks; // subject_id -> mark
  final double obtained;
  final double total;
  /// Kitne subjects ke number baqi (jo class ke doosre bachchon ke lag chuke).
  final int missing;
  int position;

  ResultRow({
    required this.studentId,
    required this.name,
    required this.code,
    this.rollNo = '',
    this.fatherName = '',
    required this.marks,
    required this.obtained,
    required this.total,
    this.missing = 0,
    this.position = 0,
  });

  double get pct => total <= 0 ? 0 : obtained * 100 / total;
  String get grade => Grades.of(pct);
  bool get hasMarks => marks.isNotEmpty;
  bool get complete => hasMarks && missing == 0;

  /// Kisi bhi subject mein 33% se kam ya ghair-haazir = fail. Number poore na hon to pass nahi.
  bool get passed => complete && marks.values.every((m) => !m.absent && (m.total <= 0 || m.obtained * 100 / m.total >= Grades.passPct));
}

class Grades {
  Grades._();
  static const passPct = 33.0;

  static String of(double pct) {
    if (pct >= 90) return 'A+';
    if (pct >= 80) return 'A';
    if (pct >= 70) return 'B';
    if (pct >= 60) return 'C';
    if (pct >= 50) return 'D';
    if (pct >= passPct) return 'E';
    return 'F';
  }

  static String ordinal(int n) {
    if (n <= 0) return '-';
    final mod100 = n % 100;
    if (mod100 >= 11 && mod100 <= 13) return '${n}th';
    return switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' };
  }
}

class TimetableSlot {
  final String id;
  final String classId;
  final int day; // 1 Mon .. 6 Sat
  final int period;
  final String startTime;
  final String endTime;
  final String subject;
  final String? teacherId;
  final String teacherName;

  const TimetableSlot({
    required this.id,
    required this.classId,
    required this.day,
    required this.period,
    this.startTime = '',
    this.endTime = '',
    this.subject = '',
    this.teacherId,
    this.teacherName = '',
  });

  static const dayNames = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  factory TimetableSlot.fromMap(Map<String, Object?> m) => TimetableSlot(
        id: mStr(m, 'id'),
        classId: mStr(m, 'class_id'),
        day: mInt(m, 'day'),
        period: mInt(m, 'period'),
        startTime: mStr(m, 'start_time'),
        endTime: mStr(m, 'end_time'),
        subject: mStr(m, 'subject'),
        teacherId: mStrN(m, 'teacher_id'),
        teacherName: mStr(m, 'teacher_name'),
      );
}

class Homework {
  final String id;
  final String classId;
  final String date;
  final String subject;
  final String body;
  final String byUser;
  final String className;

  const Homework({
    required this.id,
    required this.classId,
    required this.date,
    this.subject = '',
    required this.body,
    this.byUser = '',
    this.className = '',
  });

  factory Homework.fromMap(Map<String, Object?> m) => Homework(
        id: mStr(m, 'id'),
        classId: mStr(m, 'class_id'),
        date: mStr(m, 'date'),
        subject: mStr(m, 'subject'),
        body: mStr(m, 'body'),
        byUser: mStr(m, 'by_user'),
        className: mStr(m, 'class_label'),
      );
}

class Enquiry {
  final String id;
  final String name;
  final String fatherName;
  final String phone;
  final String classWanted;
  final String date;
  final String? followUp;
  final String source;
  final String status; // new / follow / admitted / closed
  final String notes;
  final String? studentId;

  const Enquiry({
    required this.id,
    required this.name,
    this.fatherName = '',
    this.phone = '',
    this.classWanted = '',
    required this.date,
    this.followUp,
    this.source = '',
    this.status = 'new',
    this.notes = '',
    this.studentId,
  });

  static const statuses = ['new', 'follow', 'admitted', 'closed'];
  static String statusLabel(String s) => switch (s) {
        'follow' => Loc.t('Follow-up', 'فالو اپ'),
        'admitted' => Loc.t('Admitted', 'داخل ہو گیا'),
        'closed' => Loc.t('Closed', 'بند'),
        _ => Loc.t('New', 'نیا'),
      };

  bool get open => status == 'new' || status == 'follow';

  factory Enquiry.fromMap(Map<String, Object?> m) => Enquiry(
        id: mStr(m, 'id'),
        name: mStr(m, 'name'),
        fatherName: mStr(m, 'father_name'),
        phone: mStr(m, 'phone'),
        classWanted: mStr(m, 'class_wanted'),
        date: mStr(m, 'date'),
        followUp: mStrN(m, 'follow_up'),
        source: mStr(m, 'source'),
        status: mStr(m, 'status').isEmpty ? 'new' : mStr(m, 'status'),
        notes: mStr(m, 'notes'),
        studentId: mStrN(m, 'student_id'),
      );

  Map<String, Object?> toMap() => {
        'name': name.trim(),
        'father_name': fatherName.trim(),
        'phone': phone.trim(),
        'class_wanted': classWanted.trim(),
        'date': date,
        'follow_up': followUp,
        'source': source.trim(),
        'status': status,
        'notes': notes.trim(),
        'student_id': studentId,
      };
}

class Notice {
  final String id;
  final String title;
  final String body;
  final String audience; // all / class / staff
  final String? classId;
  final String date;
  final String byUser;
  final String className;

  const Notice({
    required this.id,
    required this.title,
    this.body = '',
    this.audience = 'all',
    this.classId,
    required this.date,
    this.byUser = '',
    this.className = '',
  });

  factory Notice.fromMap(Map<String, Object?> m) => Notice(
        id: mStr(m, 'id'),
        title: mStr(m, 'title'),
        body: mStr(m, 'body'),
        audience: mStr(m, 'audience').isEmpty ? 'all' : mStr(m, 'audience'),
        classId: mStrN(m, 'class_id'),
        date: mStr(m, 'date'),
        byUser: mStr(m, 'by_user'),
        className: mStr(m, 'class_label'),
      );
}
