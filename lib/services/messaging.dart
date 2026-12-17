import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/user_repository.dart';
import '../models/models.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';

/// WhatsApp / call / reminder text.
class Messaging {
  Messaging._();

  static Future<void> whatsApp(BuildContext context, String phone, String text) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final digits = Fmt.whatsAppDigits(phone);
    if (digits.length < 10) {
      messenger?.showSnackBar(SnackBar(content: Text(Loc.t('Phone number missing / wrong', 'فون نمبر غلط یا خالی'))));
      return;
    }
    final uri = Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        await Clipboard.setData(ClipboardData(text: text));
        messenger?.showSnackBar(
            SnackBar(content: Text(Loc.t('WhatsApp not found — message copied', 'واٹس ایپ نہیں ملا — پیغام کاپی ہو گیا'))));
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      messenger?.showSnackBar(SnackBar(content: Text(Loc.t('Message copied', 'پیغام کاپی ہو گیا'))));
    }
  }

  static Future<void> call(BuildContext context, String phone) async {
    final p = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (p.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: p));
    } catch (_) {}
  }

  /// Kisi bhi app (WhatsApp group, SMS...) mein bhejne ke liye share sheet; PC par copy.
  static Future<void> share(BuildContext context, String text, {String subject = ''}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await Share.share(text, subject: subject.isEmpty ? null : subject);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      messenger?.showSnackBar(SnackBar(content: Text(Loc.t('Message copied', 'پیغام کاپی ہو گیا'))));
    }
  }

  /// Fee reminder (Settings ka template). [months] = 'Nov 2026, Dec 2026'.
  static String reminderText(StudentSummary s, {List<String> months = const []}) {
    final due = Fmt.today().add(const Duration(days: 3));
    return GymSettings.reminderTemplate
        .replaceAll('{name}', s.student.name)
        .replaceAll('{father}', s.student.fatherName)
        .replaceAll('{school}', GymSettings.schoolName)
        .replaceAll('{class}', s.className)
        .replaceAll('{dues}', Fmt.money(s.dues))
        .replaceAll('{months}', months.isEmpty ? '' : ' (${months.join(', ')})')
        .replaceAll('{date}', Fmt.dateOf(due));
  }

  /// Fee wasool hone ke baad receipt text (WhatsApp).
  static String receiptText(Payment p, {double balance = 0, String forMonths = ''}) {
    final b = StringBuffer()
      ..writeln('*${GymSettings.schoolName}* — Fee Receipt')
      ..writeln('Receipt: ${p.receiptNo}')
      ..writeln('Date: ${Fmt.date(p.paidOn)}')
      ..writeln('Student: ${p.studentName} (${p.studentCode})');
    if (p.fatherName.isNotEmpty) b.writeln('Father: ${p.fatherName}');
    if (p.className.isNotEmpty) b.writeln('Class: ${p.className}');
    if (forMonths.isNotEmpty) b.writeln('For: $forMonths');
    b
      ..writeln('Paid: *${Fmt.money(p.abs)}* (${p.method})')
      ..writeln(balance > 0.5
          ? 'Balance due: ${Fmt.money(balance)}'
          : (balance < -0.5 ? 'Advance: ${Fmt.money(-balance)}' : 'Balance: Clear ✓'))
      ..writeln()
      ..write('JazakAllah! Thank you.');
    return b.toString();
  }

  /// Challan ka khulasa (WhatsApp).
  static String challanText(Challan c, List<ChallanItem> items, {double previous = 0}) {
    final b = StringBuffer()
      ..writeln('*${GymSettings.schoolName}* — Fee Challan')
      ..writeln('Challan: ${c.challanNo}  ·  ${c.title}')
      ..writeln('Student: ${c.studentName} (${c.studentCode})${c.className.isEmpty ? '' : ' · ${c.className}'}')
      ..writeln();
    for (final i in items) {
      b.writeln('• ${i.head}: ${Fmt.money(i.amount)}');
    }
    if (c.discount > 0) b.writeln('• Concession: -${Fmt.money(c.discount)}');
    if (c.fine > 0) b.writeln('• Late fine: ${Fmt.money(c.fine)}');
    b.writeln('Total: *${Fmt.money(c.total)}*');
    if (previous > 0.5) b.writeln('Previous dues: ${Fmt.money(previous)}\nPayable: *${Fmt.money(previous + c.total)}*');
    if (c.dueDate.isNotEmpty) b.writeln('Due date: ${Fmt.date(c.dueDate)}');
    b.write('— ${GymSettings.schoolName}');
    return b.toString();
  }

  /// Ghair-haazir bachche ke waldain ko.
  static String absentText(String student, String className, String date) =>
      'Assalam o Alaikum!\n'
      'Respected parent, $student ($className) is absent from ${GymSettings.schoolName} today (${Fmt.date(date)}).\n'
      'Please inform the school about the reason. Thank you.\n'
      '— ${GymSettings.schoolName}';

  static String homeworkText(String className, String date, List<(String, String)> items) {
    final b = StringBuffer()
      ..writeln('*${GymSettings.schoolName}* — Homework / Diary')
      ..writeln('$className · ${Fmt.date(date)}')
      ..writeln();
    for (final (sub, body) in items) {
      b.writeln(sub.isEmpty ? '• $body' : '• *$sub:* $body');
    }
    return b.toString().trim();
  }

  static String noticeText(String title, String body) =>
      '*${GymSettings.schoolName}* — Notice\n*$title*\n${body.trim().isEmpty ? '' : '\n${body.trim()}\n'}\n— ${GymSettings.schoolName}';
}
