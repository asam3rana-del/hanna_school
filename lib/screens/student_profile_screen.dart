import 'package:flutter/material.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../services/messaging.dart';
import '../services/pdf_service.dart';
import '../services/perm.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'attendance_screen.dart' show attColor;
import 'fee_sheets.dart';
import 'office_screens.dart';
import 'student_form_screen.dart';

/// Student ki poori tafseel + fee ka khaata.
class StudentProfileScreen extends StatefulWidget {
  final String studentId;
  const StudentProfileScreen({super.key, required this.studentId});

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> with AutoRefresh {
  StudentSummary? _s;
  List<LedgerLine> _ledger = [];
  List<StudentSummary> _siblings = [];
  AttSummary _att = const AttSummary();
  List<(String, String)> _absentDays = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final s = await StudentRepo.summary(widget.studentId);
    final l = s == null ? <LedgerLine>[] : await StudentRepo.ledger(widget.studentId);
    final sib = s == null ? <StudentSummary>[] : await StudentRepo.siblings(s.student.familyCode, exceptId: s.student.id);
    final (mf, mt) = monthRange(ymOf(Fmt.today()));
    final att = await AttendanceRepo.studentSummary(widget.studentId, mf, mt);
    final days = (await AttendanceRepo.studentDays(widget.studentId)).where((d) => d.$2 != Att.present).take(8).toList();
    if (!mounted) return;
    setState(() {
      _att = att;
      _absentDays = days;
      _s = s;
      _ledger = l;
      _siblings = sib;
      _loaded = true;
    });
  }

  Future<void> _menu(String v) async {
    final s = _s;
    if (s == null) return;
    switch (v) {
      case 'edit':
        await push(context, StudentFormScreen(student: s.student));
        break;
      case 'left':
      case 'passed':
        final ok = await confirm(
          context,
          v == 'left' ? Loc.t('Mark as left?', 'چھوڑ گیا؟') : Loc.t('Mark as passed out?', 'فارغ التحصیل؟'),
          Loc.t('No new monthly challans will be made. Dues (if any) stay in the record.',
              'نئے ماہانہ چالان نہیں بنیں گے۔ بقایا (اگر ہے) ریکارڈ میں رہے گا۔'),
        );
        if (ok) await StudentRepo.setStatus(s.student.id, v);
        break;
      case 'active':
        await StudentRepo.setStatus(s.student.id, 'active');
        break;
      case 'delete':
        final ok = await confirm(
          context,
          Loc.t('Delete student?', 'طالب علم مٹائیں؟'),
          Loc.t('All challans and payments of this student will also be deleted. Better: mark as "Left".',
              'اس کے تمام چالان اور ادائیگیاں بھی مٹ جائیں گی۔ بہتر: "چھوڑ گیا" کریں۔'),
          danger: true,
          yes: Loc.t('Delete', 'مٹائیں'),
        );
        if (!ok) return;
        try {
          await StudentRepo.delete(s.student.id);
          if (mounted) Navigator.pop(context);
        } catch (e) {
          if (mounted) toast(context, e is ArgumentError ? '${e.message}' : '$e');
        }
        break;
    }
  }

  Future<void> _printStatement() async {
    final s = _s;
    if (s == null) return;
    final unpaid = await StudentRepo.unpaidChallans(s.student.id);
    if (unpaid.isEmpty) {
      if (mounted) toast(context, Loc.t('No unpaid challan', 'کوئی باقی چالان نہیں'));
      return;
    }
    // Sab se naya baqi challan (pichla baqaya us par "Previous dues" ban kar aata hai).
    final latest = unpaid.last.$1;
    final data = await PdfService.challanData(latest);
    final b = await PdfService.challans([data]);
    await PdfService.printPdf(b, 'Challan ${latest.challanNo}');
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (!_loaded) {
      return Scaffold(backgroundColor: pal.bg, appBar: gymAppBar(''), body: Center(child: CircularProgressIndicator(color: pal.gold)));
    }
    if (s == null) {
      return Scaffold(
        backgroundColor: pal.bg,
        appBar: gymAppBar(Loc.t('Student', 'طالب علم')),
        body: EmptyState(icon: Icons.person_off_outlined, title: Loc.t('Student not found', 'طالب علم نہیں ملا')),
      );
    }
    final st = s.student;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(st.name, subtitle: '${st.code} · ${s.className}', actions: [
        PopupMenuButton<String>(
          color: pal.card,
          onSelected: _menu,
          itemBuilder: (_) => [
            PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'تبدیل کریں'))),
            if (st.isActive) PopupMenuItem(value: 'left', child: Text(Loc.t('Mark as left', 'چھوڑ گیا'))),
            if (st.isActive) PopupMenuItem(value: 'passed', child: Text(Loc.t('Mark as passed out', 'فارغ التحصیل'))),
            if (!st.isActive) PopupMenuItem(value: 'active', child: Text(Loc.t('Make active again', 'دوبارہ فعال کریں'))),
            if (Perm.canDeleteStudent) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'مٹائیں'), style: TextStyle(color: pal.red))),
          ],
        ),
      ]),
      body: RefreshIndicator(
        color: pal.gold,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          HeroHeader(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                MemberAvatar(memberId: st.id, name: st.name, hasPhoto: st.hasPhoto, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(st.name, style: TextStyle(color: pal.onHeader, fontSize: 20, fontWeight: FontWeight.w900)),
                    if (st.fatherName.isNotEmpty)
                      Text(Loc.t('s/o ${st.fatherName}', 'والد: ${st.fatherName}'),
                          style: TextStyle(color: pal.onHeader.withValues(alpha: 0.7))),
                    const SizedBox(height: 4),
                    Text('${s.className}${st.rollNo.isEmpty ? '' : ' · Roll ${st.rollNo}'}',
                        style: TextStyle(color: pal.gold, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      s.dues > 0 ? Fmt.money(s.dues) : (s.advance > 0 ? Fmt.money(s.advance) : Loc.t('Clear', 'صاف')),
                      style: TextStyle(
                          color: s.dues > 0 ? const Color(0xFFFF8A80) : pal.onHeader, fontSize: 26, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      s.dues > 0 ? Loc.t('Total dues', 'کل بقایا') : (s.advance > 0 ? Loc.t('Advance', 'ایڈوانس') : Loc.t('No dues', 'کوئی بقایا نہیں')),
                      style: TextStyle(color: pal.onHeader.withValues(alpha: 0.6), fontSize: 12),
                    ),
                  ]),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: pal.gold, foregroundColor: pal.onGold),
                  onPressed: () => showReceiveFeeSheet(context, s),
                  icon: const Icon(Icons.payments_outlined),
                  label: Text(Loc.t('Receive fee', 'فیس وصول')),
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (st.phone.isNotEmpty)
              _chip(Icons.call_outlined, Loc.t('Call', 'کال'), () => Messaging.call(context, st.phone)),
            if (s.dues > 0 && (st.phone.isNotEmpty || st.phone2.isNotEmpty))
              _chip(Icons.chat_outlined, Loc.t('Fee reminder', 'فیس یاد دہانی'), () => sendDuesReminder(context, s)),
            if (s.dues > 0) _chip(Icons.print_outlined, Loc.t('Print challan', 'چالان پرنٹ'), _printStatement),
            if (Perm.canGenerateChallans)
              _chip(Icons.add_card_outlined, Loc.t('Add fee / charge', 'فیس / چارج'), () => showAddChargeSheet(context, st)),
            _chip(Icons.description_outlined, Loc.t('Documents', 'کاغذات'), () => showStudentDocuments(context, s)),
            _chip(Icons.edit_outlined, Loc.t('Edit', 'تبدیل'), () => _menu('edit')),
          ]),
          if (!st.isActive)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PCard(
                borderColor: pal.amber.withValues(alpha: 0.6),
                child: Row(children: [
                  Icon(Icons.info_outline, color: pal.amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      st.status == 'passed'
                          ? Loc.t('Passed out on ${Fmt.date(st.leftOn)}', '${Fmt.date(st.leftOn)} کو فارغ')
                          : Loc.t('Left school on ${Fmt.date(st.leftOn)}', '${Fmt.date(st.leftOn)} کو اسکول چھوڑا'),
                      style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700),
                    ),
                  ),
                ]),
              ),
            ),
          SectionTitle(Loc.t('Attendance · ${Fmt.monthLabel(Fmt.today())}', 'حاضری · ${Fmt.monthLabel(Fmt.today())}')),
          PCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                Pill('P ${_att.present}', color: pal.green, soft: pal.greenSoft),
                Pill('A ${_att.absent}', color: pal.red, soft: pal.redSoft),
                Pill('L ${_att.late}', color: pal.amber, soft: pal.amberSoft),
                Pill('Lv ${_att.leave}', color: pal.blue, soft: pal.blueSoft),
                if (_att.days > 0) Pill('${_att.pct.toStringAsFixed(0)}%', color: pal.ink, soft: pal.cardAlt),
              ]),
              if (_absentDays.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final d in _absentDays)
                    Text('${Fmt.date(d.$1)} ${Att.short(d.$2)}', style: TextStyle(color: attColor(d.$2), fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ],
            ]),
          ),
          SectionTitle(Loc.t('Fee record', 'فیس کا ریکارڈ')),
          if (_ledger.isEmpty)
            PCard(child: Text(Loc.t('No challan or payment yet', 'ابھی کوئی چالان یا ادائیگی نہیں'), style: TextStyle(color: pal.muted)))
          else
            PCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [for (final l in _ledger) _ledgerRow(l)]),
            ),
          if (_siblings.isNotEmpty) ...[
            SectionTitle(Loc.t('Siblings', 'بہن بھائی')),
            PCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final x in _siblings)
                  StudentTile(s: x, onTap: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => StudentProfileScreen(studentId: x.student.id)))),
              ]),
            ),
          ],
          SectionTitle(Loc.t('Details', 'تفصیل')),
          PCard(
            child: Column(children: [
              InfoRow(Loc.t('Admission no', 'داخلہ نمبر'), st.code, icon: Icons.badge_outlined),
              InfoRow(Loc.t('Admission date', 'تاریخ داخلہ'), Fmt.date(st.admissionDate), icon: Icons.event),
              InfoRow(Loc.t('Phone', 'فون'), [st.phone, st.phone2].where((e) => e.isNotEmpty).join(' / '), icon: Icons.phone_outlined),
              InfoRow(Loc.t('Date of birth', 'تاریخ پیدائش'), st.dob == null ? '' : Fmt.date(st.dob), icon: Icons.cake_outlined),
              InfoRow(Loc.t('B-Form', 'بی فارم'), st.bForm, icon: Icons.credit_card),
              InfoRow(Loc.t('Concession', 'رعایت'), st.concession > 0 ? '${Fmt.money(st.concession)} / month' : '', icon: Icons.discount_outlined),
              InfoRow(Loc.t('Transport', 'ٹرانسپورٹ'), st.transportFee > 0 ? '${Fmt.money(st.transportFee)} / month' : '',
                  icon: Icons.directions_bus_outlined),
              InfoRow(Loc.t('Family code', 'فیملی کوڈ'), st.familyCode, icon: Icons.family_restroom),
              InfoRow(Loc.t('Address', 'پتہ'), st.address, icon: Icons.place_outlined),
              if (st.notes.isNotEmpty) InfoRow(Loc.t('Notes', 'نوٹس'), st.notes, icon: Icons.notes),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) => ActionChip(
        avatar: Icon(icon, size: 18, color: pal.gold),
        label: Text(label, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600)),
        backgroundColor: pal.card,
        side: BorderSide(color: pal.border),
        onPressed: onTap,
      );

  Widget _ledgerRow(LedgerLine l) {
    final c = l.challan;
    final p = l.payment;
    final isPay = p != null;
    final isRefund = p != null && p.isRefund;
    final payAmount = p?.amount ?? 0;
    final color = isPay ? (isRefund ? pal.amber : pal.green) : pal.ink;
    return ListTile(
      dense: true,
      onTap: () {
        if (c != null) showChallanActions(context, c);
        if (p != null) showPaymentOptions(context, p);
      },
      leading: CircleAvatar(
        radius: 17,
        backgroundColor: isPay ? (isRefund ? pal.amberSoft : pal.greenSoft) : pal.goldSoft,
        child: Icon(isPay ? (isRefund ? Icons.undo : Icons.south_west) : Icons.receipt_long_outlined, size: 17,
            color: isPay ? color : pal.gold),
      ),
      title: Text(l.title, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
      subtitle: Text(
        '${Fmt.date(l.date)}${c != null ? ' · ${c.challanNo}' : ''}${p != null && p.note.isNotEmpty && !p.isRefund ? ' · ${p.note}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: pal.muted, fontSize: 12),
      ),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(
          isPay ? (isRefund ? '+${Fmt.number(-payAmount)}' : '-${Fmt.number(payAmount)}') : '+${Fmt.number(l.debit)}',
          style: TextStyle(color: isPay ? color : pal.ink, fontWeight: FontWeight.w800),
        ),
        Text(Loc.t('Bal ${Fmt.number(l.balance)}', 'بقایا ${Fmt.number(l.balance)}'), style: TextStyle(color: pal.muted, fontSize: 11)),
      ]),
    );
  }
}
