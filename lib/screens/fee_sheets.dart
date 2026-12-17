import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/messaging.dart';
import '../services/pdf_service.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/ui.dart';

String _err(Object e) {
  if (e is ArgumentError) return '${e.message}';
  return '$e';
}

// =====================================================================================================
// Student dhoondna
// =====================================================================================================

/// Naam / admission no / walid / phone likh kar student chunein.
Future<StudentSummary?> pickStudent(BuildContext context, {bool activeOnly = false}) {
  return showGymSheet<StudentSummary>(
    context,
    title: Loc.t('Find student', 'طالب علم تلاش کریں'),
    builder: (ctx) => _StudentPicker(activeOnly: activeOnly),
  );
}

class _StudentPicker extends StatefulWidget {
  final bool activeOnly;
  const _StudentPicker({this.activeOnly = false});

  @override
  State<_StudentPicker> createState() => _StudentPickerState();
}

class _StudentPickerState extends State<_StudentPicker> {
  final _q = TextEditingController();
  List<StudentSummary> _list = [];
  int _seq = 0;

  Future<void> _search(String t) async {
    final n = ++_seq;
    final r = await StudentRepo.search(t, activeOnly: widget.activeOnly);
    if (mounted && n == _seq) setState(() => _list = r);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _q,
          autofocus: true,
          onChanged: _search,
          decoration: ThemeManager.field(Loc.t('Name, Adm. No, father, phone', 'نام، داخلہ نمبر، والد، فون'), icon: Icons.search),
        ),
        const SizedBox(height: 10),
        if (_q.text.trim().isNotEmpty && _list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(Loc.t('No student found', 'کوئی طالب علم نہیں ملا'), textAlign: TextAlign.center, style: TextStyle(color: pal.muted)),
          ),
        for (final s in _list)
          StudentTile(s: s, onTap: () => Navigator.pop(context, s)),
      ]);
}

/// Student ki ek line (avatar, naam, class, baqaya).
class StudentTile extends StatelessWidget {
  final StudentSummary s;
  final VoidCallback? onTap;
  final Widget? trailing;
  final String? subtitle;
  const StudentTile({super.key, required this.s, this.onTap, this.trailing, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final st = s.student;
    final sub = subtitle ??
        [
          st.code,
          if (s.className.isNotEmpty) s.className,
          if (st.rollNo.isNotEmpty) Loc.t('Roll ${st.rollNo}', 'رول ${st.rollNo}'),
          if (st.fatherName.isNotEmpty) Loc.t('s/o ${st.fatherName}', 'والد ${st.fatherName}'),
        ].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      onTap: onTap,
      leading: MemberAvatar(memberId: st.id, name: st.name, hasPhoto: st.hasPhoto, size: 42),
      title: Text(st.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
      subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
      trailing: trailing ?? DuesPill(s),
    );
  }
}

/// Baqaya / advance / clear ka nishan.
class DuesPill extends StatelessWidget {
  final StudentSummary s;
  const DuesPill(this.s, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!s.student.isActive) {
      return Pill(s.student.status == 'passed' ? Loc.t('Passed out', 'فارغ') : Loc.t('Left', 'چھوڑ گیا'),
          color: pal.muted, soft: pal.cardAlt);
    }
    if (s.dues > 0) return Pill(Fmt.money(s.dues), color: pal.red, soft: pal.redSoft);
    if (s.advance > 0) return Pill(Loc.t('Adv ${Fmt.number(s.advance)}', 'ایڈوانس ${Fmt.number(s.advance)}'), color: pal.blue, soft: pal.blueSoft);
    return Pill(Loc.t('Clear', 'صاف'), color: pal.green, soft: pal.greenSoft, icon: Icons.check);
  }
}

// =====================================================================================================
// Fee wasool karna
// =====================================================================================================

/// Fee wasool. Wapas: bani hui payment (receipt ke saath) ya null.
Future<Payment?> showReceiveFeeSheet(BuildContext context, StudentSummary s) async {
  final unpaid = await StudentRepo.unpaidChallans(s.student.id);
  if (!context.mounted) return null;
  final p = await showGymSheet<Payment>(
    context,
    title: Loc.t('Receive fee', 'فیس وصول کریں'),
    builder: (ctx) => _ReceiveFee(s: s, unpaid: unpaid),
  );
  if (p != null && context.mounted) {
    final bal = await PaymentRepo.balanceOf(p.studentId);
    if (!context.mounted) return p;
    await showReceiptActions(context, p, balance: bal, forMonths: _coveredLabel(unpaid, p.amount));
  }
  return p;
}

/// [amount] se kaun se challan poore / adhoore ada hue (purane pehle).
String _coveredLabel(List<(Challan, double)> unpaid, double amount) {
  var left = amount;
  final out = <String>[];
  for (final (c, due) in unpaid) {
    if (left <= 0.5) break;
    final label = c.kind == 'monthly' ? Challan.monthLabel(c.month) : c.title;
    out.add(left + 0.5 >= due ? label : '$label (part)');
    left -= due;
  }
  return out.join(', ');
}

class _ReceiveFee extends StatefulWidget {
  final StudentSummary s;
  final List<(Challan, double)> unpaid;
  const _ReceiveFee({required this.s, required this.unpaid});

  @override
  State<_ReceiveFee> createState() => _ReceiveFeeState();
}

class _ReceiveFeeState extends State<_ReceiveFee> {
  late final TextEditingController _amount;
  final _note = TextEditingController();
  String _method = 'Cash';
  DateTime _date = Fmt.today();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = widget.s.dues;
    _amount = TextEditingController(text: d > 0 ? d.toStringAsFixed(0) : '');
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amt = Fmt.toDouble(_amount.text);
    if (amt <= 0) {
      setState(() => _error = Loc.t('Enter amount', 'رقم لکھیں'));
      return;
    }
    if (await PaymentRepo.recentDuplicate(widget.s.student.id, amt)) {
      if (!mounted) return;
      final ok = await confirm(
          context,
          Loc.t('Already received?', 'پہلے ہی وصول؟'),
          Loc.t('The same amount was received from this student in the last 2 minutes. Receive again?',
              'اسی طالب علم سے یہی رقم پچھلے 2 منٹ میں وصول ہو چکی ہے۔ دوبارہ وصول کریں؟'));
      if (!ok) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final covered = _coveredLabel(widget.unpaid, amt);
      final note = _note.text.trim().isNotEmpty ? _note.text.trim() : covered;
      final p = await PaymentRepo.create(
        studentId: widget.s.student.id,
        challanId: widget.unpaid.isEmpty ? null : widget.unpaid.first.$1.id,
        amount: amt,
        method: _method,
        date: _date,
        note: note,
      );
      if (mounted) Navigator.pop(context, p);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _err(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final amt = Fmt.toDouble(_amount.text);
    final after = s.balance - amt;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      StudentTile(s: s),
      const SizedBox(height: 8),
      if (widget.unpaid.isNotEmpty)
        PCard(
          padding: const EdgeInsets.all(12),
          color: pal.cardAlt,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(Loc.t('Unpaid', 'باقی فیس'), style: TextStyle(color: pal.muted, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            for (final (c, due) in widget.unpaid)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(child: Text(c.title, style: TextStyle(color: pal.ink))),
                  Text(Fmt.money(due), style: TextStyle(color: pal.red, fontWeight: FontWeight.w700)),
                ]),
              ),
            Divider(color: pal.border),
            Row(children: [
              Expanded(child: Text(Loc.t('Total dues', 'کل بقایا'), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800))),
              Text(Fmt.money(s.dues), style: TextStyle(color: pal.red, fontWeight: FontWeight.w900)),
            ]),
          ]),
        )
      else
        PCard(
          padding: const EdgeInsets.all(12),
          color: pal.cardAlt,
          child: Text(
            s.advance > 0
                ? Loc.t('No dues. Advance: ${Fmt.money(s.advance)}', 'کوئی بقایا نہیں۔ ایڈوانس: ${Fmt.money(s.advance)}')
                : Loc.t('No dues. Payment will be kept as advance.', 'کوئی بقایا نہیں۔ رقم ایڈوانس میں رہے گی۔'),
            style: TextStyle(color: pal.muted),
          ),
        ),
      const SizedBox(height: 14),
      TextField(
        controller: _amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        style: TextStyle(color: pal.ink, fontSize: 20, fontWeight: FontWeight.w800),
        decoration: ThemeManager.field(Loc.t('Amount received', 'وصول رقم'), icon: Icons.payments_outlined, prefixText: '${Fmt.currency} '),
      ),
      if (s.dues > 0) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (c, due) in widget.unpaid.take(3))
            ActionChip(
              label: Text(Loc.t('Only ${c.kind == 'monthly' ? Challan.monthLabel(c.month) : c.title}', 'صرف ${c.kind == 'monthly' ? Challan.monthLabel(c.month) : c.title}')),
              onPressed: () => setState(() => _amount.text = due.toStringAsFixed(0)),
            ),
          ActionChip(
            label: Text(Loc.t('Full ${Fmt.number(s.dues)}', 'پوری ${Fmt.number(s.dues)}')),
            onPressed: () => setState(() => _amount.text = s.dues.toStringAsFixed(0)),
          ),
        ]),
      ],
      const SizedBox(height: 12),
      ChoiceChips<String>(
        options: [for (final m in paymentMethods) (m, m)],
        value: _method,
        onChanged: (v) => setState(() => _method = v),
      ),
      const SizedBox(height: 12),
      DateField(label: Loc.t('Date', 'تاریخ'), value: _date, last: Fmt.today(), onChanged: (d) => setState(() => _date = d)),
      const SizedBox(height: 12),
      TextField(controller: _note, decoration: ThemeManager.field(Loc.t('Note (optional)', 'نوٹ (اختیاری)'), icon: Icons.notes)),
      const SizedBox(height: 12),
      if (amt > 0)
        Text(
          after > 0.5
              ? Loc.t('Balance after this: ${Fmt.money(after)}', 'اس کے بعد بقایا: ${Fmt.money(after)}')
              : (after < -0.5
                  ? Loc.t('Advance after this: ${Fmt.money(-after)}', 'اس کے بعد ایڈوانس: ${Fmt.money(-after)}')
                  : Loc.t('All clear after this ✓', 'اس کے بعد سب صاف ✓')),
          textAlign: TextAlign.center,
          style: TextStyle(color: after > 0.5 ? pal.amber : pal.green, fontWeight: FontWeight.w700),
        ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.red)),
      ],
      const SizedBox(height: 14),
      GoldButton(label: Loc.t('Save & receipt', 'محفوظ کریں اور رسید'), icon: Icons.check_circle, busy: _busy, onPressed: _save),
    ]);
  }
}

// =====================================================================================================
// Receipt / challan actions
// =====================================================================================================

/// Receipt: print / PDF share / WhatsApp.
Future<void> showReceiptActions(BuildContext context, Payment p, {double? balance, String forMonths = ''}) async {
  final bal = balance ?? await PaymentRepo.balanceOf(p.studentId);
  final student = await StudentRepo.get(p.studentId);
  if (!context.mounted) return;
  await showGymSheet<void>(
    context,
    title: p.isRefund ? Loc.t('Refund saved', 'واپسی محفوظ') : Loc.t('Fee received ✓', 'فیس وصول ✓'),
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PCard(
        color: pal.cardAlt,
        child: Column(children: [
          Text(Fmt.money(p.abs), style: TextStyle(color: pal.gold, fontSize: 30, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('${p.studentName} · ${p.receiptNo}', style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            bal > 0.5
                ? Loc.t('Balance: ${Fmt.money(bal)}', 'بقایا: ${Fmt.money(bal)}')
                : (bal < -0.5 ? Loc.t('Advance: ${Fmt.money(-bal)}', 'ایڈوانس: ${Fmt.money(-bal)}') : Loc.t('All clear ✓', 'سب صاف ✓')),
            style: TextStyle(color: bal > 0.5 ? pal.amber : pal.green, fontWeight: FontWeight.w700),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      _ActionButton(
        icon: Icons.print_outlined,
        label: Loc.t('Print receipt', 'رسید پرنٹ'),
        onTap: () async {
          final b = await PdfService.receipt(payment: p, balance: bal, forMonths: forMonths);
          await PdfService.printPdf(b, 'Receipt ${p.receiptNo}');
        },
      ),
      _ActionButton(
        icon: Icons.picture_as_pdf_outlined,
        label: Loc.t('Share PDF', 'پی ڈی ایف بھیجیں'),
        onTap: () async {
          final b = await PdfService.receipt(payment: p, balance: bal, forMonths: forMonths);
          await PdfService.sharePdf(b, 'Receipt-${p.receiptNo}.pdf');
        },
      ),
      if (student != null && student.phone.isNotEmpty)
        _ActionButton(
          icon: Icons.chat_outlined,
          label: Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں'),
          onTap: () => Messaging.whatsApp(ctx, student.phone, Messaging.receiptText(p, balance: bal, forMonths: forMonths)),
        ),
      const SizedBox(height: 6),
      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Done', 'ٹھیک ہے'), style: TextStyle(color: pal.muted))),
    ]),
  );
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Future<void> Function() onTap;
  const _ActionButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            side: BorderSide(color: pal.border),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () async {
            try {
              await onTap();
            } catch (e) {
              if (context.mounted) toast(context, _err(e));
            }
          },
          icon: Icon(icon, color: pal.gold),
          label: Text(label, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
        ),
      );
}

/// Challan: tafseel + print / share / WhatsApp / cancel.
Future<void> showChallanActions(BuildContext context, Challan c) async {
  final data = await PdfService.challanData(c);
  final student = await StudentRepo.get(c.studentId);
  if (!context.mounted) return;
  final (_, items, previous) = data;
  await showGymSheet<void>(
    context,
    title: '${c.title} · ${c.challanNo}',
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PCard(
        color: pal.cardAlt,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${c.studentName} · ${c.studentCode}${c.className.isEmpty ? '' : ' · ${c.className}'}',
              style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final i in items) _line(i.head, Fmt.money(i.amount)),
          if (c.discount > 0) _line(Loc.t('Concession', 'رعایت'), '- ${Fmt.money(c.discount)}'),
          if (c.fine > 0) _line(Loc.t('Late fine', 'لیٹ جرمانہ'), Fmt.money(c.fine)),
          Divider(color: pal.border),
          _line(Loc.t('Total', 'کل'), Fmt.money(c.total), bold: true),
          _line(Loc.t('Due date', 'آخری تاریخ'), Fmt.date(c.dueDate)),
          if (c.cancelled)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Pill(Loc.t('Cancelled', 'منسوخ'), color: pal.red, soft: pal.redSoft),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      if (!c.cancelled) ...[
        _ActionButton(
          icon: Icons.print_outlined,
          label: Loc.t('Print challan (3 copies)', 'چالان پرنٹ (3 کاپیاں)'),
          onTap: () async {
            final b = await PdfService.challans([data]);
            await PdfService.printPdf(b, 'Challan ${c.challanNo}');
          },
        ),
        _ActionButton(
          icon: Icons.picture_as_pdf_outlined,
          label: Loc.t('Share PDF', 'پی ڈی ایف بھیجیں'),
          onTap: () async {
            final b = await PdfService.challans([data]);
            await PdfService.sharePdf(b, 'Challan-${c.challanNo}.pdf');
          },
        ),
        if (student != null && student.phone.isNotEmpty)
          _ActionButton(
            icon: Icons.chat_outlined,
            label: Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں'),
            onTap: () => Messaging.whatsApp(ctx, student.phone, Messaging.challanText(c, items, previous: previous)),
          ),
        if (Perm.canGenerateChallans)
          _ActionButton(
            icon: Icons.edit_outlined,
            label: Loc.t('Edit amounts', 'رقم درست کریں'),
            onTap: () async {
              Navigator.pop(ctx);
              await _editChallan(context, c, items);
            },
          ),
        if (Perm.canCancelChallan)
          _ActionButton(
            icon: Icons.block,
            label: Loc.t('Cancel challan', 'چالان منسوخ کریں'),
            onTap: () async {
              final ok = await confirm(ctx, Loc.t('Cancel challan?', 'چالان منسوخ؟'),
                  Loc.t('This fee will be removed from the student\'s dues.', 'یہ فیس طالب علم کے بقایا سے ہٹ جائے گی۔'),
                  danger: true, yes: Loc.t('Cancel challan', 'منسوخ کریں'));
              if (!ok) return;
              await ChallanRepo.cancel(c.id);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
      ],
      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Close', 'بند کریں'), style: TextStyle(color: pal.muted))),
    ]),
  );
}

Widget _line(String a, String b, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(a, style: TextStyle(color: bold ? pal.ink : pal.muted, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
        Text(b, style: TextStyle(color: pal.ink, fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
      ]),
    );

// =====================================================================================================
// Ezafi fee / purana baqaya (ek student)
// =====================================================================================================

/// Kitabein, uniform, exam fee, purana baqaya... ek student par alag challan.
Future<bool> showAddChargeSheet(BuildContext context, Student s) async {
  final head = TextEditingController();
  final amount = TextEditingController();
  var kind = 'charge';
  var due = Fmt.today().add(const Duration(days: 7));
  String? error;
  var busy = false;
  const presets = ['Exam fee', 'Annual charges', 'Books', 'Uniform', 'Stationery', 'Admission fee', 'Sports / Trip'];
  final r = await showGymSheet<bool>(
    context,
    title: Loc.t('Add fee / charge', 'فیس / چارج شامل کریں'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${s.name} · ${s.code}', style: TextStyle(color: pal.muted)),
        const SizedBox(height: 12),
        ChoiceChips<String>(
          options: [
            ('charge', Loc.t('New charge', 'نیا چارج')),
            ('opening', Loc.t('Previous balance', 'پچھلا بقایا')),
          ],
          value: kind,
          onChanged: (v) => setS(() => kind = v),
        ),
        const SizedBox(height: 12),
        if (kind == 'charge') ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in presets) ActionChip(label: Text(p), onPressed: () => setS(() => head.text = p)),
          ]),
          const SizedBox(height: 10),
          TextField(controller: head, decoration: ThemeManager.field(Loc.t('Fee name', 'فیس کا نام'), icon: Icons.label_outline)),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: ThemeManager.field(Loc.t('Amount', 'رقم'), icon: Icons.payments_outlined, prefixText: '${Fmt.currency} '),
        ),
        const SizedBox(height: 10),
        if (kind == 'charge')
          DateField(label: Loc.t('Due date', 'آخری تاریخ'), value: due, onChanged: (d) => setS(() => due = d)),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(error!, style: TextStyle(color: pal.red)),
        ],
        const SizedBox(height: 14),
        GoldButton(
          label: Loc.t('Add', 'شامل کریں'),
          busy: busy,
          onPressed: () async {
            final a = Fmt.toDouble(amount.text);
            final h = kind == 'opening' ? 'Previous balance' : head.text.trim();
            if (h.isEmpty || a <= 0) {
              setS(() => error = Loc.t('Enter name and amount', 'نام اور رقم لکھیں'));
              return;
            }
            setS(() => busy = true);
            try {
              await ChallanRepo.createSingle(
                student: s,
                kind: h == 'Admission fee' ? 'admission' : kind,
                items: [(h, a)],
                dueDate: kind == 'opening' ? Fmt.today() : due,
                note: h,
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              setS(() {
                busy = false;
                error = _err(e);
              });
            }
          },
        ),
      ]),
    ),
  );
  return r ?? false;
}

// =====================================================================================================
// Refund
// =====================================================================================================

Future<void> showRefundSheet(BuildContext context, Payment p) async {
  final amount = TextEditingController(text: p.amount.toStringAsFixed(0));
  final reason = TextEditingController();
  var method = p.method;
  String? error;
  var busy = false;
  final done = await showGymSheet<Payment>(
    context,
    title: Loc.t('Refund', 'رقم واپس'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${p.receiptNo} · ${p.studentName} · ${Fmt.money(p.amount)}', style: TextStyle(color: pal.muted)),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: ThemeManager.field(Loc.t('Refund amount', 'واپسی رقم'), icon: Icons.undo, prefixText: '${Fmt.currency} '),
        ),
        const SizedBox(height: 10),
        ChoiceChips<String>(options: [for (final m in paymentMethods) (m, m)], value: method, onChanged: (v) => setS(() => method = v)),
        const SizedBox(height: 10),
        TextField(controller: reason, decoration: ThemeManager.field(Loc.t('Reason', 'وجہ'), icon: Icons.notes)),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(error!, style: TextStyle(color: pal.red)),
        ],
        const SizedBox(height: 14),
        GoldButton(
          label: Loc.t('Save refund', 'واپسی محفوظ کریں'),
          icon: Icons.undo,
          busy: busy,
          onPressed: () async {
            setS(() => busy = true);
            try {
              final r = await PaymentRepo.refund(p, amount: Fmt.toDouble(amount.text), method: method, reason: reason.text.trim());
              if (ctx.mounted) Navigator.pop(ctx, r);
            } catch (e) {
              setS(() {
                busy = false;
                error = _err(e);
              });
            }
          },
        ),
      ]),
    ),
  );
  if (done != null && context.mounted) await showReceiptActions(context, done);
}

/// Payment par tap: receipt dobara / refund / delete.
Future<void> showPaymentOptions(BuildContext context, Payment p) async {
  await showGymSheet<void>(
    context,
    title: '${p.receiptNo} · ${Fmt.money(p.abs)}',
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${p.studentName} · ${Fmt.date(p.paidOn)} · ${p.method}${p.note.isEmpty ? '' : '\n${p.note}'}',
          style: TextStyle(color: pal.muted)),
      const SizedBox(height: 14),
      _ActionButton(
        icon: Icons.receipt_long_outlined,
        label: Loc.t('Receipt (print / share)', 'رسید (پرنٹ / بھیجیں)'),
        onTap: () async {
          Navigator.pop(ctx);
          await showReceiptActions(context, p, forMonths: p.isRefund ? '' : p.note);
        },
      ),
      if (!p.isRefund && Perm.canRefund)
        _ActionButton(
          icon: Icons.undo,
          label: Loc.t('Refund', 'رقم واپس کریں'),
          onTap: () async {
            Navigator.pop(ctx);
            await showRefundSheet(context, p);
          },
        ),
      if (Perm.canDeletePayment(p.paidOn))
        _ActionButton(
          icon: Icons.delete_outline,
          label: Loc.t('Delete (wrong entry)', 'مٹائیں (غلط اندراج)'),
          onTap: () async {
            final ok = await confirm(ctx, Loc.t('Delete payment?', 'ادائیگی مٹائیں؟'),
                Loc.t('Only for a wrong entry. It will be recorded in the audit log.', 'صرف غلط اندراج کے لیے۔ آڈٹ لاگ میں درج ہو گا۔'),
                danger: true, yes: Loc.t('Delete', 'مٹائیں'));
            if (!ok) return;
            await PaymentRepo.delete(p.id);
            if (ctx.mounted) Navigator.pop(ctx);
          },
        ),
    ]),
  );
}

/// Baqaya ka WhatsApp reminder (mahinon ke naam ke saath).
Future<void> sendDuesReminder(BuildContext context, StudentSummary s, {List<String>? months}) async {
  final m = months ?? (await StudentRepo.unpaidChallans(s.student.id)).map((e) => e.$1.kind == 'monthly' ? Challan.monthLabel(e.$1.month) : e.$1.title).toList();
  if (!context.mounted) return;
  final phone = s.student.phone.isNotEmpty ? s.student.phone : s.student.phone2;
  await Messaging.whatsApp(context, phone, Messaging.reminderText(s, months: m));
}

Future<void> _editChallan(BuildContext context, Challan c, List<ChallanItem> items) async {
  final ctl = {for (final i in items) i.id: TextEditingController(text: i.amount.toStringAsFixed(0))};
  final disc = TextEditingController(text: c.discount > 0 ? c.discount.toStringAsFixed(0) : '');
  final fine = TextEditingController(text: c.fine > 0 ? c.fine.toStringAsFixed(0) : '');
  var due = Fmt.parseYmd(c.dueDate) ?? Fmt.today();
  String? error;
  await showGymSheet<void>(
    context,
    title: Loc.t('Edit ${c.challanNo}', '${c.challanNo} درست کریں'),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final gross = ctl.values.fold<double>(0, (a, t) => a + Fmt.toDouble(t.text));
      final total = gross - Fmt.toDouble(disc.text) + Fmt.toDouble(fine.text);
      Widget f(TextEditingController t, String label) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: t,
              keyboardType: TextInputType.number,
              onChanged: (_) => setS(() {}),
              decoration: ThemeManager.field(label, prefixText: '${Fmt.currency} '),
            ),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${c.studentName} · ${c.title}', style: TextStyle(color: pal.muted)),
        const SizedBox(height: 10),
        for (final i in items) f(ctl[i.id]!, i.head),
        f(disc, Loc.t('Concession', 'رعایت')),
        f(fine, Loc.t('Late fine', 'لیٹ جرمانہ')),
        DateField(label: Loc.t('Due date', 'آخری تاریخ'), value: due, onChanged: (d) => setS(() => due = d)),
        const SizedBox(height: 10),
        Text(Loc.t('New total: ${Fmt.money(total)}', 'نیا کل: ${Fmt.money(total)}'),
            textAlign: TextAlign.center, style: TextStyle(color: pal.gold, fontWeight: FontWeight.w900, fontSize: 18)),
        if (error != null) Text(error!, style: TextStyle(color: pal.red)),
        const SizedBox(height: 12),
        GoldButton(
          label: Loc.t('Save', 'محفوظ کریں'),
          onPressed: () async {
            try {
              await ChallanRepo.editAmounts(c, {for (final e in ctl.entries) e.key: Fmt.toDouble(e.value.text)},
                  discount: Fmt.toDouble(disc.text), fine: Fmt.toDouble(fine.text), dueDate: due);
              if (ctx.mounted) Navigator.pop(ctx);
            } catch (e) {
              setS(() => error = _err(e));
            }
          },
        ),
      ]);
    }),
  );
}
