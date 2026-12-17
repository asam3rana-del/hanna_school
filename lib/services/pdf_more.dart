import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../app_info.dart';
import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../db/user_repository.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../utils/fmt.dart';
import '../utils/pdf_urdu.dart';

/// School ke baqi kaghazat: result card, class result, certificates, ID card, timetable, salary slip, parent report.
class PdfMore {
  PdfMore._();

  static const gold = PdfColor.fromInt(0xFFB8912B);
  static const goldLight = PdfColor.fromInt(0xFFF3E9CC);
  static const navy = PdfColor.fromInt(0xFF0E2A55);
  static const black = PdfColor.fromInt(0xFF15151A);
  static const muted = PdfColor.fromInt(0xFF6F6A5F);
  static const line = PdfColor.fromInt(0xFFE6DFCF);
  static const white = PdfColor.fromInt(0xFFFFFFFF);

  static String _latin(String s) =>
      String.fromCharCodes(s.runes.map((r) => r == 0x2014 || r == 0x2013 ? 0x2D : r).where((r) => r <= 0xFF));

  static pw.Widget t(String s, {double size = 9, bool bold = false, PdfColor color = black, pw.TextAlign align = pw.TextAlign.left}) {
    final u = UrduPdf.widget(s, fontSize: size, argb: color.toInt(), bold: bold);
    if (u != null) return u;
    return pw.Text(_latin(s),
        textAlign: align,
        style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color));
  }

  static pw.ImageProvider? _img(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    try {
      return pw.MemoryImage(base64Decode(b64));
    } catch (_) {
      return null;
    }
  }

  /// School ka logo (Settings > watermark) agar laga ho.
  static pw.ImageProvider? get logo => _img(GymSettings.watermark);

  static pw.Widget head({double size = 15, String? title}) {
    final lg = logo;
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        if (lg != null) pw.Container(width: size * 3.4, height: size * 3.4, margin: const pw.EdgeInsets.only(right: 10), child: pw.Image(lg, fit: pw.BoxFit.contain)),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
            t(GymSettings.schoolName.toUpperCase(), size: size, bold: true, color: navy),
            if (GymSettings.gymTagline.isNotEmpty) t(GymSettings.gymTagline, size: size * 0.55, color: muted),
            if (GymSettings.gymAddress.isNotEmpty) t(GymSettings.gymAddress, size: size * 0.55, color: muted),
            if (GymSettings.gymPhone.isNotEmpty) t('Ph: ${GymSettings.gymPhone}', size: size * 0.55, color: muted),
          ]),
        ),
        if (lg != null) pw.SizedBox(width: size * 3.4 + 10),
      ]),
      pw.SizedBox(height: 6),
      pw.Container(height: 2, color: gold),
      if (title != null) ...[
        pw.SizedBox(height: 8),
        pw.Center(
          child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: pw.BoxDecoration(color: navy, borderRadius: pw.BorderRadius.circular(12)),
            child: t(title, size: size * 0.75, bold: true, color: white),
          ),
        ),
      ],
      pw.SizedBox(height: 10),
    ]);
  }

  static pw.Widget kv(String k, String v, {double size = 10, double w = 110}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: w, child: t(k, size: size, color: muted)),
          pw.Expanded(child: t(v.isEmpty ? '-' : v, size: size, bold: true)),
        ]),
      );

  static pw.Widget cell(String s, {bool bold = false, double size = 9, PdfColor color = black, pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3), child: t(s, size: size, bold: bold, color: color, align: align));

  static pw.Widget signatures(List<String> who) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          for (final w in who)
            pw.Column(children: [
              pw.Container(width: 120, height: 0.8, color: black),
              pw.SizedBox(height: 3),
              t(w, size: 9, color: muted),
            ]),
        ],
      );

  static pw.Widget footer() => pw.Center(child: t('Powered by ${AppInfo.business} · ${AppInfo.supportPhone}', size: 6.5, color: muted));

  static Future<Uint8List> _doc(String title, PdfPageFormat format, List<pw.Widget> Function() pages) async {
    pages(); // pehla pass: Urdu text ki tasveerein
    await UrduPdf.flush();
    final doc = pw.Document(title: title, author: GymSettings.schoolName);
    for (final p in pages()) {
      doc.addPage(pw.Page(pageFormat: format, build: (_) => p));
    }
    return doc.save();
  }

  static PdfPageFormat get a4 => PdfPageFormat.a4.copyWith(marginLeft: 28, marginRight: 28, marginTop: 28, marginBottom: 24);

  // ---------------- result card ----------------

  static pw.Widget _resultCard(Exam exam, String className, ResultRow r, List<Subject> subjects, int classSize, AttSummary? att) {
    final rows = <pw.TableRow>[
      pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
        cell('Subject', bold: true),
        cell('Total', bold: true, align: pw.TextAlign.right),
        cell('Obtained', bold: true, align: pw.TextAlign.right),
        cell('%', bold: true, align: pw.TextAlign.right),
        cell('Grade', bold: true, align: pw.TextAlign.center),
      ]),
      for (final s in subjects)
        if (r.marks[s.id] != null)
          () {
            final m = r.marks[s.id]!;
            final pct = m.total <= 0 ? 0.0 : m.obtained * 100 / m.total;
            final fail = m.absent || pct < Grades.passPct;
            return pw.TableRow(children: [
              cell(s.name),
              cell(Fmt.decimal(m.total), align: pw.TextAlign.right),
              cell(m.absent ? 'Absent' : Fmt.decimal(m.obtained), align: pw.TextAlign.right, color: fail ? PdfColors.red800 : black, bold: fail),
              cell(m.absent ? '-' : '${pct.toStringAsFixed(0)}%', align: pw.TextAlign.right),
              cell(m.absent ? '-' : Grades.of(pct), align: pw.TextAlign.center, bold: true),
            ]);
          }(),
      pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
        cell('TOTAL', bold: true),
        cell(Fmt.decimal(r.total), bold: true, align: pw.TextAlign.right),
        cell(Fmt.decimal(r.obtained), bold: true, align: pw.TextAlign.right),
        cell('${r.pct.toStringAsFixed(1)}%', bold: true, align: pw.TextAlign.right),
        cell(r.grade, bold: true, align: pw.TextAlign.center),
      ]),
    ];
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      head(title: 'RESULT CARD  ·  ${exam.name.toUpperCase()}${exam.session.isEmpty ? '' : '  ·  ${exam.session}'}'),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(children: [
            kv('Student', r.name),
            kv('Father', r.fatherName),
            kv('Class', className),
          ]),
        ),
        pw.SizedBox(width: 20),
        pw.Expanded(
          child: pw.Column(children: [
            kv('Adm. No', r.code),
            kv('Roll No', r.rollNo),
            kv('Position', r.position > 0 ? '${Grades.ordinal(r.position)} of $classSize' : '-'),
          ]),
        ),
      ]),
      pw.SizedBox(height: 10),
      pw.Table(
        border: pw.TableBorder.all(color: line, width: 0.6),
        columnWidths: const {
          0: pw.FlexColumnWidth(3),
          1: pw.FlexColumnWidth(1.2),
          2: pw.FlexColumnWidth(1.4),
          3: pw.FlexColumnWidth(1.2),
          4: pw.FlexColumnWidth(1),
        },
        children: rows,
      ),
      pw.SizedBox(height: 12),
      pw.Row(children: [
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: r.passed ? PdfColors.green700 : PdfColors.red700, width: 1.2), borderRadius: pw.BorderRadius.circular(6)),
            child: pw.Center(
                child: t(r.missing > 0 ? 'RESULT: INCOMPLETE' : (r.passed ? 'RESULT: PASS' : 'RESULT: FAIL'),
                    size: 12, bold: true, color: r.missing > 0 ? PdfColors.orange800 : (r.passed ? PdfColors.green800 : PdfColors.red800))),
          ),
        ),
        if (att != null && att.days > 0) ...[
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: line), borderRadius: pw.BorderRadius.circular(6)),
              child: pw.Center(child: t('Attendance: ${att.attended}/${att.days} (${att.pct.toStringAsFixed(0)}%)', size: 10, bold: true)),
            ),
          ),
        ],
      ]),
      pw.SizedBox(height: 10),
      t('Grades: A+ 90%+ · A 80% · B 70% · C 60% · D 50% · E 33% · F below 33% (fail)', size: 7.5, color: muted),
      pw.SizedBox(height: 10),
      t('Remarks: ____________________________________________________________', size: 10, color: muted),
      pw.Spacer(),
      signatures(['Class Teacher', 'Principal', 'Parent']),
      pw.SizedBox(height: 10),
      footer(),
    ]);
  }

  /// Class ke sab (ya chune hue) students ke result card — har student aik A4 page.
  static Future<Uint8List> resultCards(Exam exam, SchoolClass cls, List<ResultRow> rows, List<Subject> subjects,
      {Map<String, AttSummary> attendance = const {}}) {
    final withMarks = rows.where((r) => r.hasMarks).toList();
    final ranked = rows.where((r) => r.complete).length;
    return _doc('Result cards ${exam.name}', a4,
        () => [for (final r in withMarks) _resultCard(exam, cls.label, r, subjects, ranked, attendance[r.studentId])]);
  }

  /// Poori class ka natija aik sheet par (landscape).
  static Future<Uint8List> classResultSheet(Exam exam, SchoolClass cls, List<ResultRow> rows, List<Subject> subjects) async {
    final list = rows.where((r) => r.hasMarks).toList();
    pw.Widget table(List<ResultRow> part) => pw.Table(
          border: pw.TableBorder.all(color: line, width: 0.5),
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
              cell('Pos', bold: true, size: 8),
              cell('Roll', bold: true, size: 8),
              cell('Student', bold: true, size: 8),
              for (final s in subjects) cell('${s.name}\n(${Fmt.decimal(s.totalMarks)})', bold: true, size: 7, align: pw.TextAlign.center),
              cell('Total', bold: true, size: 8, align: pw.TextAlign.right),
              cell('%', bold: true, size: 8, align: pw.TextAlign.right),
              cell('Grade', bold: true, size: 8, align: pw.TextAlign.center),
            ]),
            for (final r in part)
              pw.TableRow(children: [
                cell(Grades.ordinal(r.position), size: 8, bold: true),
                cell(r.rollNo, size: 8),
                cell(r.name, size: 8, bold: true),
                for (final s in subjects)
                  cell(r.marks[s.id] == null ? '' : (r.marks[s.id]!.absent ? 'Abs' : Fmt.decimal(r.marks[s.id]!.obtained)),
                      size: 8, align: pw.TextAlign.center),
                cell('${Fmt.decimal(r.obtained)}/${Fmt.decimal(r.total)}', size: 8, align: pw.TextAlign.right),
                cell(r.pct.toStringAsFixed(1), size: 8, align: pw.TextAlign.right),
                cell(r.grade, size: 8, bold: true, align: pw.TextAlign.center, color: r.passed ? black : PdfColors.red800),
              ]),
          ],
        );
    table(list);
    await UrduPdf.flush();
    final doc = pw.Document(title: 'Result ${exam.name} ${cls.label}', author: GymSettings.schoolName);
    final passed = list.where((r) => r.passed).length;
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape.copyWith(marginLeft: 22, marginRight: 22, marginTop: 22, marginBottom: 22),
      header: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        head(size: 13, title: '${exam.name.toUpperCase()} RESULT  ·  ${cls.label}'),
        t('${list.length} students · passed $passed · failed ${list.length - passed}', size: 9, color: muted),
        pw.SizedBox(height: 6),
      ]),
      footer: (ctx) => pw.Align(alignment: pw.Alignment.centerRight, child: t('Page ${ctx.pageNumber}/${ctx.pagesCount}', size: 7, color: muted)),
      build: (_) => [for (var i = 0; i < list.length; i += 25) table(list.sublist(i, i + 25 > list.length ? list.length : i + 25))],
    ));
    return doc.save();
  }

  // ---------------- certificates ----------------

  static pw.Widget _frame(pw.Widget child) => pw.Container(
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: gold, width: 3)),
        child: pw.Container(
          padding: const pw.EdgeInsets.all(22),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: navy, width: 0.8)),
          child: child,
        ),
      );

  /// School leaving certificate.
  static Future<Uint8List> leavingCertificate(
    Student s, {
    required String className,
    required String leavingDate,
    required String reason,
    required String conduct,
    String certificateNo = '',
    bool duesClear = true,
  }) {
    final female = s.gender == 'female';
    final he = female ? 'she' : 'he';
    final hisCap = female ? 'Her' : 'His';
    final him = female ? 'her' : 'him';
    final sonOf = female ? 'daughter of' : 'son of';
    return _doc('Leaving certificate ${s.code}', a4, () => [
          _frame(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            head(size: 16, title: 'SCHOOL LEAVING CERTIFICATE'),
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              t('Certificate No: ${certificateNo.isEmpty ? '-' : certificateNo}', size: 10),
              t('Date: ${Fmt.dateOf(Fmt.today())}', size: 10),
            ]),
            pw.SizedBox(height: 18),
            pw.Paragraph(
              text: _latin('This is to certify that ${s.name}, $sonOf ${s.fatherName.isEmpty ? '________' : s.fatherName}, '
                  'Admission No. ${s.code}, was a bonafide student of this school. $hisCap date of admission was '
                  '${s.admissionDate == null ? '________' : Fmt.date(s.admissionDate)} and $he left the school on ${Fmt.date(leavingDate)} '
                  'while studying in $className.'),
              style: const pw.TextStyle(fontSize: 12, lineSpacing: 6),
            ),
            pw.SizedBox(height: 8),
            kv('Date of birth', s.dob == null ? '' : Fmt.date(s.dob), size: 11, w: 150),
            kv('B-Form / CNIC', s.bForm, size: 11, w: 150),
            kv('Class at leaving', className, size: 11, w: 150),
            kv('Reason for leaving', reason, size: 11, w: 150),
            kv('Conduct', conduct, size: 11, w: 150),
            kv('School dues', duesClear ? 'Cleared' : 'Pending', size: 11, w: 150),
            pw.SizedBox(height: 14),
            pw.Paragraph(
              text: _latin('We wish $him all the best for the future.'),
              style: const pw.TextStyle(fontSize: 12),
            ),
            pw.SizedBox(height: 70),
            signatures(['Clerk', 'Principal (Stamp)']),
            pw.SizedBox(height: 16),
            footer(),
          ])),
        ]);
  }

  /// Character certificate.
  static Future<Uint8List> characterCertificate(Student s, {required String className, required String conduct, String session = ''}) {
    final sonOf = s.gender == 'female' ? 'daughter of' : 'son of';
    final he = s.gender == 'female' ? 'She' : 'He';
    final his = s.gender == 'female' ? 'her' : 'his';
    return _doc('Character certificate ${s.code}', a4, () => [
          _frame(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            head(size: 16, title: 'CHARACTER CERTIFICATE'),
            pw.Align(alignment: pw.Alignment.centerRight, child: t('Date: ${Fmt.dateOf(Fmt.today())}', size: 10)),
            pw.SizedBox(height: 24),
            pw.Paragraph(
              text: _latin('This is to certify that ${s.name}, $sonOf ${s.fatherName.isEmpty ? '________' : s.fatherName}, '
                  'Admission No. ${s.code}, is / was a student of $className${session.isEmpty ? '' : ' in session $session'} at this school. '
                  '$he bears a $conduct moral character. To the best of our knowledge, $his conduct has been satisfactory and '
                  '${s.gender == 'female' ? 'she' : 'he'} did not take part in any activity against the discipline of the school.'),
              style: const pw.TextStyle(fontSize: 12.5, lineSpacing: 7),
            ),
            pw.SizedBox(height: 10),
            pw.Paragraph(text: 'We wish ${s.gender == 'female' ? 'her' : 'him'} success in life.', style: const pw.TextStyle(fontSize: 12.5)),
            pw.SizedBox(height: 90),
            signatures(['Class Teacher', 'Principal (Stamp)']),
            pw.SizedBox(height: 16),
            footer(),
          ])),
        ]);
  }

  // ---------------- ID cards ----------------

  /// Credit-card size (85.6 × 54 mm) cards, A4 par 2 × 5. [photos] = student_id -> base64.
  static Future<Uint8List> idCards(List<StudentSummary> students, Map<String, String?> photos, {String session = ''}) async {
    const mm = PdfPageFormat.mm;
    pw.Widget card(StudentSummary x) {
      final s = x.student;
      final ph = _img(photos[s.id]);
      final lg = logo;
      return pw.Container(
        width: 85.6 * mm,
        height: 54 * mm,
        decoration: pw.BoxDecoration(border: pw.Border.all(color: gold, width: 1), borderRadius: pw.BorderRadius.circular(6), color: white),
        child: pw.Column(children: [
          pw.Container(
            height: 13 * mm,
            padding: const pw.EdgeInsets.symmetric(horizontal: 6),
            decoration: const pw.BoxDecoration(
                color: navy, borderRadius: pw.BorderRadius.only(topLeft: pw.Radius.circular(6), topRight: pw.Radius.circular(6))),
            child: pw.Row(children: [
              if (lg != null) pw.Container(width: 9 * mm, height: 9 * mm, child: pw.Image(lg, fit: pw.BoxFit.contain)),
              if (lg != null) pw.SizedBox(width: 4),
              pw.Expanded(
                child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  t(GymSettings.schoolName.toUpperCase(), size: 8.5, bold: true, color: white),
                  t('STUDENT ID CARD${session.isEmpty ? '' : '  ·  $session'}', size: 5.5, color: goldLight),
                ]),
              ),
            ]),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.all(5),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Container(
                  width: 20 * mm,
                  height: 25 * mm,
                  decoration: pw.BoxDecoration(border: pw.Border.all(color: line), color: goldLight),
                  child: ph == null ? pw.Center(child: t('PHOTO', size: 6, color: muted)) : pw.Image(ph, fit: pw.BoxFit.cover),
                ),
                pw.SizedBox(width: 6),
                pw.Expanded(
                  child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    t(s.name, size: 8.5, bold: true),
                    pw.SizedBox(height: 2),
                    _mini('Father', s.fatherName),
                    _mini('Class', x.className),
                    _mini('Adm. No', s.code),
                    if (s.rollNo.isNotEmpty) _mini('Roll No', s.rollNo),
                    _mini('Phone', s.phone),
                  ]),
                ),
              ]),
            ),
          ),
          pw.Container(
            height: 4.5 * mm,
            alignment: pw.Alignment.center,
            decoration: const pw.BoxDecoration(
                color: goldLight, borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(6), bottomRight: pw.Radius.circular(6))),
            child: t(GymSettings.gymPhone.isEmpty ? GymSettings.gymAddress : 'If found, please call ${GymSettings.gymPhone}', size: 5.5, color: muted),
          ),
        ]),
      );
    }

    List<pw.Widget> pages() {
      final out = <pw.Widget>[];
      for (var i = 0; i < students.length; i += 10) {
        final part = students.sublist(i, i + 10 > students.length ? students.length : i + 10);
        out.add(pw.Wrap(spacing: 6 * mm, runSpacing: 4 * mm, children: [for (final s in part) card(s)]));
      }
      return out;
    }

    return _doc('ID cards', PdfPageFormat.a4.copyWith(marginLeft: 12 * mm, marginRight: 12 * mm, marginTop: 10 * mm, marginBottom: 10 * mm), pages);
  }

  static pw.Widget _mini(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 1.2),
        child: pw.Row(children: [
          pw.SizedBox(width: 30, child: t(k, size: 6, color: muted)),
          pw.Expanded(child: t(v.isEmpty ? '-' : v, size: 6.8, bold: true)),
        ]),
      );

  // ---------------- timetable ----------------

  static Future<Uint8List> timetable(String className, List<TimetableSlot> slots, int periods) {
    pw.Widget body() {
      final by = {for (final s in slots) '${s.day}-${s.period}': s};
      return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        head(size: 14, title: 'TIMETABLE  ·  $className'),
        pw.Table(
          border: pw.TableBorder.all(color: line, width: 0.6),
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
              cell('Day', bold: true),
              for (var p = 1; p <= periods; p++) () {
                final any = slots.where((s) => s.period == p && s.startTime.isNotEmpty).firstOrNull;
                return cell('P$p${any == null ? '' : '\n${any.startTime}${any.endTime.isEmpty ? '' : '-${any.endTime}'}'}',
                    bold: true, size: 8, align: pw.TextAlign.center);
              }(),
            ]),
            for (var d = 1; d <= 6; d++)
              pw.TableRow(children: [
                cell(TimetableSlot.dayNames[d], bold: true),
                for (var p = 1; p <= periods; p++)
                  pw.Container(
                    height: 42,
                    padding: const pw.EdgeInsets.all(3),
                    alignment: pw.Alignment.center,
                    child: by['$d-$p'] == null
                        ? pw.SizedBox()
                        : pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
                            t(by['$d-$p']!.subject, size: 8.5, bold: true, align: pw.TextAlign.center),
                            if (by['$d-$p']!.teacherName.isNotEmpty) t(by['$d-$p']!.teacherName, size: 6.5, color: muted, align: pw.TextAlign.center),
                          ]),
                  ),
              ]),
          ],
        ),
        pw.Spacer(),
        footer(),
      ]);
    }

    return _doc('Timetable $className', PdfPageFormat.a4.landscape.copyWith(marginLeft: 22, marginRight: 22, marginTop: 22, marginBottom: 18),
        () => [body()]);
  }

  // ---------------- salary slip ----------------

  static Future<Uint8List> salarySlip(Staff s, SalaryEntry e, {AttSummary? att}) => _doc(
        'Salary slip ${s.name}',
        PdfPageFormat.a5.copyWith(marginLeft: 22, marginRight: 22, marginTop: 22, marginBottom: 18),
        () => [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            head(size: 13, title: e.isAdvance ? 'ADVANCE VOUCHER' : 'SALARY SLIP  ·  ${Challan.monthLabel(e.month).toUpperCase()}'),
            kv('Name', s.name),
            kv('Designation', s.designation),
            kv('Staff ID', s.code),
            kv('Paid on', Fmt.date(e.paidOn)),
            kv('Method', e.method),
            if (att != null && att.days > 0) kv('Attendance', '${att.attended}/${att.days} days · absent ${att.absent} · leave ${att.leave}'),
            pw.SizedBox(height: 8),
            pw.Table(border: pw.TableBorder.all(color: line, width: 0.6), children: [
              if (!e.isAdvance) ...[
                _slipRow('Basic salary', e.basic),
                if (e.allowance > 0) _slipRow('Allowance / bonus', e.allowance),
                if (e.deduction > 0) _slipRow('Deduction', -e.deduction),
                if (e.advanceCut > 0) _slipRow('Advance recovered', -e.advanceCut),
              ],
              pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
                cell(e.isAdvance ? 'ADVANCE PAID' : 'NET PAID', bold: true, size: 10),
                cell(Fmt.money(e.net), bold: true, size: 10, align: pw.TextAlign.right),
              ]),
            ]),
            if (e.note.isNotEmpty) ...[pw.SizedBox(height: 6), kv('Note', e.note)],
            pw.Spacer(),
            signatures(['Received by', 'Principal']),
            pw.SizedBox(height: 8),
            footer(),
          ]),
        ],
      );

  static pw.TableRow _slipRow(String k, double v) => pw.TableRow(children: [
        cell(k, size: 9.5),
        cell(v < 0 ? '- ${Fmt.money(-v)}' : Fmt.money(v), size: 9.5, align: pw.TextAlign.right),
      ]);

  // ---------------- parent report ----------------

  /// Waldain ke liye aik page: fee, haazri, taaza natija.
  static Future<Uint8List> parentReport(StudentSummary s, {required AttSummary month, required AttSummary session, String monthLabel = '',
      (Exam, ResultRow, List<Subject>, int)? result, List<String> unpaid = const []}) {
    final st = s.student;
    return _doc('Progress report ${st.code}', a4, () => [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            head(title: 'STUDENT PROGRESS REPORT'),
            pw.Row(children: [
              pw.Expanded(child: pw.Column(children: [kv('Student', st.name), kv('Father', st.fatherName), kv('Class', s.className)])),
              pw.SizedBox(width: 20),
              pw.Expanded(child: pw.Column(children: [kv('Adm. No', st.code), kv('Roll No', st.rollNo), kv('Date', Fmt.dateOf(Fmt.today()))])),
            ]),
            pw.SizedBox(height: 12),
            _box('FEE', [
              kv('Status', s.dues > 0 ? 'Dues: ${Fmt.money(s.dues)}' : (s.advance > 0 ? 'Advance: ${Fmt.money(s.advance)}' : 'All paid')),
              if (unpaid.isNotEmpty) kv('Unpaid', unpaid.join(', ')),
              if (s.lastPaidOn != null) kv('Last payment', Fmt.date(s.lastPaidOn)),
            ]),
            pw.SizedBox(height: 10),
            _box('ATTENDANCE', [
              kv(monthLabel.isEmpty ? 'This month' : monthLabel,
                  month.days == 0 ? 'Not marked' : '${month.attended}/${month.days} days (${month.pct.toStringAsFixed(0)}%) · absent ${month.absent} · leave ${month.leave}'),
              kv('This session',
                  session.days == 0 ? 'Not marked' : '${session.attended}/${session.days} days (${session.pct.toStringAsFixed(0)}%)'),
            ]),
            pw.SizedBox(height: 10),
            if (result != null)
              _box('RESULT  ·  ${result.$1.name}', [
                pw.Table(border: pw.TableBorder.all(color: line, width: 0.5), children: [
                  pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
                    cell('Subject', bold: true),
                    cell('Marks', bold: true, align: pw.TextAlign.right),
                    cell('Grade', bold: true, align: pw.TextAlign.center),
                  ]),
                  for (final sub in result.$3)
                    if (result.$2.marks[sub.id] != null)
                      pw.TableRow(children: [
                        cell(sub.name),
                        cell(result.$2.marks[sub.id]!.absent
                            ? 'Absent'
                            : '${Fmt.decimal(result.$2.marks[sub.id]!.obtained)} / ${Fmt.decimal(result.$2.marks[sub.id]!.total)}',
                            align: pw.TextAlign.right),
                        cell(result.$2.marks[sub.id]!.absent
                            ? '-'
                            : Grades.of(result.$2.marks[sub.id]!.total <= 0 ? 0 : result.$2.marks[sub.id]!.obtained * 100 / result.$2.marks[sub.id]!.total),
                            align: pw.TextAlign.center),
                      ]),
                ]),
                pw.SizedBox(height: 6),
                kv('Total', '${Fmt.decimal(result.$2.obtained)} / ${Fmt.decimal(result.$2.total)} (${result.$2.pct.toStringAsFixed(1)}%) · Grade ${result.$2.grade}'),
                kv('Position', result.$2.position > 0 ? '${Grades.ordinal(result.$2.position)} of ${result.$4}' : '-'),
              ])
            else
              _box('RESULT', [t('No exam result yet', size: 10, color: muted)]),
            pw.SizedBox(height: 12),
            t('Teacher remarks: _________________________________________________', size: 10, color: muted),
            pw.Spacer(),
            signatures(['Class Teacher', 'Principal']),
            pw.SizedBox(height: 10),
            footer(),
          ]),
        ]);
  }

  static pw.Widget _box(String title, List<pw.Widget> children) => pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: line), borderRadius: pw.BorderRadius.circular(6)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          t(title, size: 10, bold: true, color: gold),
          pw.SizedBox(height: 4),
          ...children,
        ]),
      );

  // ---------------- attendance register ----------------

  /// Class ka mahana haazri register (landscape).
  static Future<Uint8List> attendanceRegister(SchoolClass cls, String ym, List<StudentSummary> students, Map<String, Map<String, String>> data) async {
    final (f, to) = monthRange(ym);
    final first = Fmt.parseYmd(f)!;
    final days = Fmt.parseYmd(to)!.day;
    pw.Widget table(List<StudentSummary> part) => pw.Table(
          border: pw.TableBorder.all(color: line, width: 0.4),
          columnWidths: {0: const pw.FixedColumnWidth(110), for (var d = 1; d <= days; d++) d: const pw.FixedColumnWidth(17)},
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: goldLight), children: [
              cell('Student', bold: true, size: 7),
              for (var d = 1; d <= days; d++) cell('$d', bold: true, size: 6.5, align: pw.TextAlign.center),
              cell('P', bold: true, size: 7, align: pw.TextAlign.center),
              cell('A', bold: true, size: 7, align: pw.TextAlign.center),
              cell('%', bold: true, size: 7, align: pw.TextAlign.center),
            ]),
            for (final s in part)
              () {
                final m = data[s.student.id] ?? const <String, String>{};
                var sum = const AttSummary();
                for (final v in m.values) {
                  sum = sum.add(v);
                }
                return pw.TableRow(children: [
                  cell('${s.student.rollNo.isEmpty ? '' : '${s.student.rollNo}. '}${s.student.name}', size: 7),
                  for (var d = 1; d <= days; d++)
                    () {
                      final key = Fmt.ymd(DateTime.utc(first.year, first.month, d));
                      final v = m[key];
                      return cell(v == null ? '' : Att.short(v),
                          size: 6.5, align: pw.TextAlign.center, bold: v == Att.absent, color: v == Att.absent ? PdfColors.red800 : black);
                    }(),
                  cell('${sum.attended}', size: 7, align: pw.TextAlign.center),
                  cell('${sum.absent}', size: 7, align: pw.TextAlign.center),
                  cell(sum.days == 0 ? '-' : sum.pct.toStringAsFixed(0), size: 7, align: pw.TextAlign.center),
                ]);
              }(),
          ],
        );
    table(students);
    await UrduPdf.flush();
    final doc = pw.Document(title: 'Attendance ${cls.label}', author: GymSettings.schoolName);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape.copyWith(marginLeft: 14, marginRight: 14, marginTop: 16, marginBottom: 16),
      header: (_) => head(size: 12, title: 'ATTENDANCE REGISTER  ·  ${cls.label}  ·  ${Challan.monthLabel(ym)}'),
      build: (_) => [for (var i = 0; i < students.length; i += 28) table(students.sublist(i, i + 28 > students.length ? students.length : i + 28))],
    ));
    return doc.save();
  }
}

/// Parent report ke liye data jama karna.
Future<Uint8List> buildParentReport(StudentSummary s) async {
  final now = Fmt.today();
  final ym = ymOf(now);
  final (mf, mt) = monthRange(ym);
  // Session: April se (Pakistan ka aam taleemi saal).
  final sessionStart = DateTime.utc(now.month >= 4 ? now.year : now.year - 1, 4, 1);
  final month = await AttendanceRepo.studentSummary(s.student.id, mf, mt);
  final session = await AttendanceRepo.studentSummary(s.student.id, Fmt.ymd(sessionStart), Fmt.ymd(now));
  final result = await ExamRepo.latestFor(s.student);
  final unpaid = (await StudentRepo.unpaidChallans(s.student.id)).map((e) => e.$1.kind == 'monthly' ? Challan.monthLabel(e.$1.month) : e.$1.title).toList();
  return PdfMore.parentReport(s, month: month, session: session, monthLabel: Fmt.monthLabel(now), result: result, unpaid: unpaid);
}
