import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../app_info.dart';
import '../db/school_repo.dart';
import '../db/user_repository.dart';
import '../models/models.dart';
import '../utils/fmt.dart';
import '../utils/pdf_urdu.dart';

/// Fee receipt (80mm roll), fee challan (A4: Parent / School / Bank copy) aur defaulters list (A4).
class PdfService {
  PdfService._();

  static const _gold = PdfColor.fromInt(0xFFB8912B);
  static const _goldLight = PdfColor.fromInt(0xFFF3E9CC);
  static const _black = PdfColor.fromInt(0xFF15151A);
  static const _muted = PdfColor.fromInt(0xFF6F6A5F);
  static const _line = PdfColor.fromInt(0xFFE6DFCF);

  /// PDF ka built-in font sirf Latin parhta hai — baqi huroof hata do (Urdu alag tasveer ban kar aata hai).
  static String _latin(String s) =>
      String.fromCharCodes(s.runes.map((r) => r == 0x2014 || r == 0x2013 ? 0x2D : r).where((r) => r <= 0xFF));

  static pw.Widget _t(String s,
      {double size = 9, bool bold = false, PdfColor color = _black, pw.TextAlign align = pw.TextAlign.left}) {
    final u = UrduPdf.widget(s, fontSize: size, argb: color.toInt(), bold: bold);
    if (u != null) return u;
    return pw.Text(
      _latin(s),
      textAlign: align,
      style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color),
    );
  }

  static pw.Widget _row(String label, String value, {bool bold = false, double size = 8.5, double labelWidth = 62}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.6),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: labelWidth, child: _t(label, size: size, color: _muted)),
          pw.Expanded(child: _t(value, size: size, bold: bold)),
        ]),
      );

  static pw.Widget _amountRow(String label, String value, {bool bold = false, double size = 8.5, PdfColor color = _black}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.6),
        child: pw.Row(children: [
          pw.Expanded(child: _t(label, size: size, bold: bold, color: color)),
          _t(value, size: size, bold: bold, color: color),
        ]),
      );

  /// School ka sar-nama (naam, tagline, pata, phone).
  static List<pw.Widget> _schoolHead({double size = 13}) => [
        pw.Center(child: _t(GymSettings.schoolName.toUpperCase(), size: size, bold: true)),
        if (GymSettings.gymTagline.isNotEmpty) pw.Center(child: _t(GymSettings.gymTagline, size: size * 0.55, color: _muted)),
        if (GymSettings.gymAddress.isNotEmpty) pw.Center(child: _t(GymSettings.gymAddress, size: size * 0.55, color: _muted)),
        if (GymSettings.gymPhone.isNotEmpty) pw.Center(child: _t('Ph: ${GymSettings.gymPhone}', size: size * 0.55, color: _muted)),
      ];

  // ---------------- receipt (80mm) ----------------

  static Future<Uint8List> receipt({required Payment payment, double balance = 0, String forMonths = ''}) async {
    pw.Widget body() => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          ..._schoolHead(size: 13),
          pw.SizedBox(height: 6),
          pw.Container(height: 2, color: _gold),
          pw.SizedBox(height: 6),
          pw.Center(child: _t(payment.isRefund ? 'REFUND RECEIPT' : 'FEE RECEIPT', size: 10, bold: true, color: _gold)),
          pw.SizedBox(height: 6),
          _row('Receipt #', payment.receiptNo, bold: true),
          _row('Date', Fmt.date(payment.paidOn)),
          _row('Student', payment.studentName, bold: true),
          _row('Adm. No', payment.studentCode),
          if (payment.fatherName.isNotEmpty) _row('Father', payment.fatherName),
          if (payment.className.isNotEmpty) _row('Class', payment.className),
          if (forMonths.isNotEmpty) _row('For', forMonths),
          pw.SizedBox(height: 4),
          pw.Divider(color: _line, thickness: 0.8),
          _amountRow('${payment.isRefund ? 'REFUNDED' : 'PAID'} (${payment.method})', Fmt.money(payment.abs), bold: true, size: 11),
          _amountRow(balance < -0.5 ? 'Advance' : 'Balance', balance > 0.5 ? Fmt.money(balance) : (balance < -0.5 ? Fmt.money(-balance) : 'Clear'),
              size: 9, color: _muted),
          pw.Divider(color: _line, thickness: 0.8),
          if (payment.note.isNotEmpty) _row('Note', payment.note),
          if (payment.receivedBy.isNotEmpty) _row('Received by', payment.receivedBy),
          pw.SizedBox(height: 8),
          pw.Center(child: _t(GymSettings.receiptNote, size: 7.5, color: _muted, align: pw.TextAlign.center)),
          pw.SizedBox(height: 6),
          pw.Center(child: _t('Powered by ${AppInfo.business} · ${AppInfo.supportPhone}', size: 6.5, color: _muted)),
        ]);

    body();
    await UrduPdf.flush();
    final doc = pw.Document(title: 'Receipt ${payment.receiptNo}', author: GymSettings.schoolName);
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80.copyWith(marginLeft: 12, marginRight: 12, marginTop: 14, marginBottom: 14),
      build: (_) => body(),
    ));
    return doc.save();
  }

  // ---------------- challan (A4 landscape, 3 copies) ----------------

  static pw.Widget _challanCopy(String copy, Challan c, List<ChallanItem> items, double previous) {
    final payable = c.total + (previous > 0 ? previous : 0);
    final afterDue = GymSettings.lateFine > 0 && c.fine <= 0 ? payable + GymSettings.lateFine : 0.0;
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _gold, width: 1), borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        ..._schoolHead(size: 12),
        pw.SizedBox(height: 4),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          color: _goldLight,
          child: pw.Center(child: _t('FEE CHALLAN  ·  $copy', size: 8.5, bold: true, color: _black)),
        ),
        pw.SizedBox(height: 5),
        _row('Challan #', c.challanNo, bold: true, size: 8),
        _row('For', c.title, size: 8),
        _row('Issue date', Fmt.date(c.issueDate), size: 8),
        _row('Due date', c.dueDate.isEmpty ? '-' : Fmt.date(c.dueDate), bold: true, size: 8),
        pw.Divider(color: _line, thickness: 0.6),
        _row('Student', c.studentName, bold: true, size: 8),
        _row('Adm. No', c.studentCode, size: 8),
        if (c.fatherName.isNotEmpty) _row('Father', c.fatherName, size: 8),
        if (c.className.isNotEmpty) _row('Class', c.className, size: 8),
        pw.Divider(color: _line, thickness: 0.6),
        for (final i in items) _amountRow(i.head, Fmt.money(i.amount), size: 8),
        if (c.discount > 0) _amountRow('Concession', '- ${Fmt.money(c.discount)}', size: 8),
        if (c.fine > 0) _amountRow('Late fine', Fmt.money(c.fine), size: 8),
        pw.Divider(color: _line, thickness: 0.6),
        _amountRow('This challan', Fmt.money(c.total), bold: true, size: 8.5),
        if (previous > 0.5) _amountRow('Previous dues', Fmt.money(previous), size: 8),
        if (previous < -0.5) _amountRow('Advance', '- ${Fmt.money(-previous)}', size: 8),
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 3),
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          color: _goldLight,
          child: _amountRow('PAYABLE BY DUE DATE', Fmt.money(payable < 0 ? 0 : payable), bold: true, size: 9.5),
        ),
        if (afterDue > 0) _amountRow('Payable after due date', Fmt.money(afterDue), size: 7.5, color: _muted),
        if (GymSettings.bankDetails.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          _t(GymSettings.bankDetails, size: 7, color: _muted),
        ],
        pw.Spacer(),
        _t(GymSettings.challanNote, size: 6.5, color: _muted),
        pw.SizedBox(height: 10),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          _t('Received by: ________', size: 7, color: _muted),
          _t('Stamp', size: 7, color: _muted),
        ]),
      ]),
    );
  }

  static pw.Widget _challanPage(Challan c, List<ChallanItem> items, double previous) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          for (final (i, copy) in const ['PARENT COPY', 'SCHOOL COPY', 'BANK COPY'].indexed) ...[
            if (i > 0) pw.SizedBox(width: 10),
            pw.Expanded(child: _challanCopy(copy, c, items, previous)),
          ],
        ],
      );

  /// Ek ya kai challans (har challan ek A4 landscape page, 3 copies). [previous] = challan ke ilawa pichla baqaya.
  static Future<Uint8List> challans(List<(Challan, List<ChallanItem>, double)> list) async {
    for (final e in list) {
      _challanPage(e.$1, e.$2, e.$3);
    }
    await UrduPdf.flush();
    final doc = pw.Document(title: 'Fee challans', author: GymSettings.schoolName);
    for (final e in list) {
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape.copyWith(marginLeft: 18, marginRight: 18, marginTop: 18, marginBottom: 18),
        build: (_) => _challanPage(e.$1, e.$2, e.$3),
      ));
    }
    return doc.save();
  }

  /// Challan + us ki lines + pichla baqaya (is challan ke ilawa) — DB se jama kar ke.
  static Future<(Challan, List<ChallanItem>, double)> challanData(Challan c) async {
    final items = await ChallanRepo.items(c.id);
    final bal = await PaymentRepo.balanceOf(c.studentId);
    final previous = bal - (c.cancelled ? 0 : c.total);
    return (c, items, previous);
  }

  // ---------------- defaulters list (A4) ----------------

  static Future<Uint8List> defaulters(List<Defaulter> list, {String title = 'Fee Defaulters'}) async {
    final total = list.fold<double>(0, (a, e) => a + e.s.dues);
    final header = ['#', 'Adm. No', 'Student', 'Father', 'Class', 'Phone', 'Months', 'Dues'];
    List<pw.Widget> rowCells(int i, Defaulter d) => [
          _t('${i + 1}', size: 8),
          _t(d.s.student.code, size: 8),
          _t(d.s.student.name, size: 8, bold: true),
          _t(d.s.student.fatherName, size: 8),
          _t(d.s.className, size: 8),
          _t(d.s.student.phone, size: 8),
          _t(d.months.join(', '), size: 7),
          _t(Fmt.number(d.s.dues), size: 8, bold: true, align: pw.TextAlign.right),
        ];
    pw.Widget table(List<Defaulter> part, int offset) => pw.Table(
          border: pw.TableBorder.all(color: _line, width: 0.5),
          columnWidths: const {
            0: pw.FixedColumnWidth(22),
            1: pw.FixedColumnWidth(58),
            2: pw.FlexColumnWidth(2.2),
            3: pw.FlexColumnWidth(2),
            4: pw.FlexColumnWidth(1.4),
            5: pw.FixedColumnWidth(70),
            6: pw.FlexColumnWidth(2),
            7: pw.FixedColumnWidth(56),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: _goldLight),
              children: [for (final h in header) pw.Padding(padding: const pw.EdgeInsets.all(3), child: _t(h, size: 8, bold: true))],
            ),
            for (var i = 0; i < part.length; i++)
              pw.TableRow(children: [
                for (final c in rowCells(offset + i, part[i])) pw.Padding(padding: const pw.EdgeInsets.all(3), child: c),
              ]),
          ],
        );
    // Pehla pass (Urdu naam tasveer).
    table(list, 0);
    await UrduPdf.flush();
    final doc = pw.Document(title: title, author: GymSettings.schoolName);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 24, marginRight: 24, marginTop: 24, marginBottom: 24),
      header: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        ..._schoolHead(size: 13),
        pw.SizedBox(height: 4),
        pw.Row(children: [
          pw.Expanded(child: _t(title, size: 11, bold: true, color: _gold)),
          _t('${Fmt.dateOf(Fmt.today())}  ·  ${list.length} students  ·  ${Fmt.money(total)}', size: 9, bold: true),
        ]),
        pw.SizedBox(height: 6),
      ]),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: _t('Page ${ctx.pageNumber} / ${ctx.pagesCount}  ·  ${AppInfo.appName}', size: 7, color: _muted),
      ),
      build: (_) => [
        for (var i = 0; i < list.length; i += 30) table(list.sublist(i, i + 30 > list.length ? list.length : i + 30), i),
      ],
    ));
    return doc.save();
  }

  // ---------------- actions ----------------

  static Future<void> printPdf(Uint8List bytes, String name) => Printing.layoutPdf(onLayout: (_) async => bytes, name: name);

  static Future<void> sharePdf(Uint8List bytes, String filename) async {
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }
}
