import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../db/user_repository.dart';
import '../models/models.dart';
import '../services/csv_io.dart';
import '../services/pdf_service.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';

/// Mahine ke fee challans: banao, print karo, late fine, poori class par ezafi fee.
class ChallansScreen extends StatefulWidget {
  const ChallansScreen({super.key});

  @override
  State<ChallansScreen> createState() => _ChallansScreenState();
}

class _ChallansScreenState extends State<ChallansScreen> with AutoRefresh {
  DateTime _month = DateTime.utc(Fmt.today().year, Fmt.today().month, 1);
  String? _classId;
  List<SchoolClass> _classes = [];
  List<Challan> _list = [];
  Map<String, double> _balance = {};
  bool _loading = true;
  bool _busy = false;

  String get _ym => ymOf(_month);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final c = await ClassRepo.all();
    final l = await ChallanRepo.ofMonth(_ym, classId: _classId);
    final sums = await StudentRepo.summaries(classId: _classId, status: '');
    if (!mounted) return;
    setState(() {
      _classes = c;
      _list = l;
      _balance = {for (final s in sums) s.student.id: s.balance};
      _loading = false;
    });
  }

  void _shift(int months) {
    _month = Fmt.addMonths(_month, months);
    _load();
  }

  Future<void> _printAll() async {
    final list = _list.where((c) => !c.cancelled).toList();
    if (list.isEmpty) return;
    setState(() => _busy = true);
    try {
      // Sasta phone 500 page aik saath nahi sambhalta — 100 100 ke hisson mein.
      const part = 100;
      final parts = (list.length / part).ceil();
      for (var i = 0; i < list.length; i += part) {
        final chunk = list.sublist(i, i + part > list.length ? list.length : i + part);
        final data = <(Challan, List<ChallanItem>, double)>[];
        for (final c in chunk) {
          data.add(await PdfService.challanData(c));
        }
        final b = await PdfService.challans(data);
        final n = i ~/ part + 1;
        await PdfService.printPdf(b, 'Challans ${Challan.monthLabel(_ym)}${parts > 1 ? ' ($n of $parts)' : ''}');
        if (parts > 1 && n < parts && mounted) {
          final go = await confirm(context, Loc.t('Part $n of $parts done', 'حصہ $n از $parts مکمل'),
              Loc.t('Print the next $part challans?', 'اگلے $part چالان پرنٹ کریں؟'), yes: Loc.t('Next', 'اگلا'));
          if (!go) break;
        }
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _lateFine() async {
    final fine = TextEditingController(text: GymSettings.lateFine > 0 ? GymSettings.lateFine.toStringAsFixed(0) : '');
    final ok = await showGymSheet<bool>(
      context,
      title: Loc.t('Late fine — ${Challan.monthLabel(_ym)}', 'لیٹ جرمانہ — ${Challan.monthLabel(_ym)}'),
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          Loc.t('Added once to every monthly challan of this month whose due date has passed and the student still has dues.',
              'اس مہینے کے ہر اس چالان پر ایک دفعہ لگے گا جس کی آخری تاریخ گزر گئی اور بقایا ابھی ہے۔'),
          style: TextStyle(color: pal.muted),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: fine,
          keyboardType: TextInputType.number,
          decoration: ThemeManager.field(Loc.t('Fine amount', 'جرمانہ رقم'), icon: Icons.gavel, prefixText: '${Fmt.currency} '),
        ),
        const SizedBox(height: 14),
        GoldButton(label: Loc.t('Apply fine', 'جرمانہ لگائیں'), icon: Icons.gavel, onPressed: () => Navigator.pop(ctx, true)),
      ]),
    );
    if (ok != true) return;
    try {
      final n = await ChallanRepo.applyLateFine(_ym, Fmt.toDouble(fine.text));
      if (mounted) toast(context, Loc.t('Fine added to $n challans', '$n چالانوں پر جرمانہ لگ گیا'));
    } catch (e) {
      if (mounted) toast(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _list.where((c) => !c.cancelled).toList();
    final total = live.fold<double>(0, (a, c) => a + c.total);
    final monthlyCount = live.where((c) => c.kind == 'monthly').length;
    final canGen = Perm.canGenerateChallans;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Fee challans', 'فیس چالان'), actions: [
        if (canGen)
          PopupMenuButton<String>(
            color: pal.card,
            onSelected: (v) {
              if (v == 'fine') _lateFine();
              if (v == 'charge') showClassChargeSheet(context, _classes, ym: _ym);
              if (v == 'csv') {
                CsvExports.challans(_ym).then((m) {
                  if (context.mounted) toast(context, m);
                });
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'charge', child: Text(Loc.t('Add fee to a class (exam, annual…)', 'پوری کلاس پر فیس (امتحان، سالانہ…)'))),
              PopupMenuItem(value: 'fine', child: Text(Loc.t('Apply late fine', 'لیٹ جرمانہ لگائیں'))),
              PopupMenuItem(value: 'csv', child: Text(Loc.t('Export month (CSV)', 'مہینہ ایکسل میں (CSV)'))),
            ],
          ),
      ]),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              PCard(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(children: [
                  IconButton(onPressed: () => _shift(-1), icon: Icon(Icons.chevron_left, color: pal.gold)),
                  Expanded(
                    child: Column(children: [
                      Text(Challan.monthLabel(_ym), style: TextStyle(color: pal.ink, fontSize: 18, fontWeight: FontWeight.w900)),
                      Text(Loc.t('${live.length} challans · ${Fmt.money(total)}', '${live.length} چالان · ${Fmt.money(total)}'),
                          style: TextStyle(color: pal.muted, fontSize: 12)),
                    ]),
                  ),
                  IconButton(onPressed: () => _shift(1), icon: Icon(Icons.chevron_right, color: pal.gold)),
                ]),
              ),
              const SizedBox(height: 10),
              ChoiceChips<String?>(
                options: [(null, Loc.t('All classes', 'سب کلاسیں')), for (final c in _classes) (c.id, c.label)],
                value: _classId,
                onChanged: (v) {
                  _classId = v;
                  _load();
                },
              ),
              const SizedBox(height: 12),
              Row(children: [
                if (canGen)
                  Expanded(
                    child: GoldButton(
                      label: monthlyCount == 0 ? Loc.t('Make challans', 'چالان بنائیں') : Loc.t('Make remaining', 'باقی بنائیں'),
                      icon: Icons.post_add,
                      onPressed: () async {
                        final n = await showGenerateSheet(context, _month, _classes);
                        if (n != null && mounted) toast(context, Loc.t('$n challans made', '$n چالان بن گئے'));
                      },
                    ),
                  ),
                if (canGen) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      side: BorderSide(color: pal.gold),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: live.isEmpty || _busy ? null : _printAll,
                    icon: _busy
                        ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pal.gold))
                        : Icon(Icons.print_outlined, color: pal.gold),
                    label: Text(Loc.t('Print all (${live.length})', 'سب پرنٹ (${live.length})'),
                        style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              if (_list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 30),
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: Loc.t('No challans for this month', 'اس مہینے کے کوئی چالان نہیں'),
                    subtitle: canGen
                        ? Loc.t('Tap "Make challans" — every active student gets this month\'s fee challan.',
                            '"چالان بنائیں" دبائیں — ہر فعال طالب علم کا اس مہینے کا چالان بن جائے گا۔')
                        : null,
                  ),
                )
              else
                for (final c in _list)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: PCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      onTap: () => showChallanActions(context, c),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.studentName, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                        subtitle: Text('${c.studentCode} · ${c.className} · ${c.title}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(Fmt.money(c.total),
                              style: TextStyle(
                                  color: c.cancelled ? pal.muted : pal.ink,
                                  fontWeight: FontWeight.w800,
                                  decoration: c.cancelled ? TextDecoration.lineThrough : null)),
                          const SizedBox(height: 2),
                          _statusPill(c),
                        ]),
                      ),
                    ),
                  ),
            ]),
    );
  }

  Widget _statusPill(Challan c) {
    if (c.cancelled) return Pill(Loc.t('Cancelled', 'منسوخ'), color: pal.muted, soft: pal.cardAlt);
    final b = _balance[c.studentId] ?? 0;
    if (b <= 0.5) return Pill(Loc.t('Paid', 'ادا'), color: pal.green, soft: pal.greenSoft);
    return Pill(Loc.t('Due ${Fmt.number(b)}', 'بقایا ${Fmt.number(b)}'), color: pal.red, soft: pal.redSoft);
  }
}

// =====================================================================================================
// Mahine ke challan banana
// =====================================================================================================

/// Wapas: kitne bane (null = cancel).
Future<int?> showGenerateSheet(BuildContext context, DateTime month, List<SchoolClass> classes) {
  return showGymSheet<int>(
    context,
    title: Loc.t('Monthly challans — ${Fmt.monthLabel(month)}', 'ماہانہ چالان — ${Fmt.monthLabel(month)}'),
    builder: (ctx) => _GenerateSheet(month: month, classes: classes.where((c) => c.active).toList()),
  );
}

class _GenerateSheet extends StatefulWidget {
  final DateTime month;
  final List<SchoolClass> classes;
  const _GenerateSheet({required this.month, required this.classes});

  @override
  State<_GenerateSheet> createState() => _GenerateSheetState();
}

class _GenerateSheetState extends State<_GenerateSheet> {
  late Set<String> _picked = {for (final c in widget.classes) c.id};
  late DateTime _issue;
  late DateTime _due;
  final List<(TextEditingController, TextEditingController)> _extra = [];
  (int, int, double)? _preview;
  bool _busy = false;
  String? _error;

  String get _ym => ymOf(widget.month);

  @override
  void initState() {
    super.initState();
    final today = Fmt.today();
    final m = widget.month;
    _issue = (today.year == m.year && today.month == m.month) ? today : DateTime.utc(m.year, m.month, 1);
    _due = DateTime.utc(m.year, m.month, GymSettings.dueDay);
    if (_due.isBefore(_issue)) _due = _issue.add(const Duration(days: 7));
    _refresh();
  }

  @override
  void dispose() {
    for (final e in _extra) {
      e.$1.dispose();
      e.$2.dispose();
    }
    super.dispose();
  }

  List<(String, double)> get _extraItems => [
        for (final e in _extra)
          if (e.$1.text.trim().isNotEmpty && Fmt.toDouble(e.$2.text) > 0) (e.$1.text.trim(), Fmt.toDouble(e.$2.text)),
      ];

  Future<void> _refresh() async {
    final p = await ChallanRepo.preview(_ym, _picked, _extraItems);
    if (mounted) setState(() => _preview = p);
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await ChallanRepo.generateMonthly(ym: _ym, classIds: _picked, issueDate: _issue, dueDate: _due, extra: _extraItems);
      if (mounted) Navigator.pop(context, n);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ArgumentError ? '${e.message}' : '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    final zeroFee = widget.classes.where((c) => _picked.contains(c.id) && c.monthlyFee <= 0 && c.studentCount > 0).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(Loc.t('Classes', 'کلاسیں'), style: TextStyle(color: pal.muted, fontWeight: FontWeight.w700))),
        TextButton(
          onPressed: () {
            setState(() => _picked = _picked.length == widget.classes.length ? <String>{} : {for (final c in widget.classes) c.id});
            _refresh();
          },
          child: Text(_picked.length == widget.classes.length ? Loc.t('None', 'کوئی نہیں') : Loc.t('All', 'سب'),
              style: TextStyle(color: pal.gold)),
        ),
      ]),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final c in widget.classes)
          FilterChip(
            selected: _picked.contains(c.id),
            selectedColor: pal.goldSoft,
            checkmarkColor: pal.gold,
            label: Text('${c.label} (${c.studentCount})'),
            onSelected: (v) {
              setState(() => v ? _picked.add(c.id) : _picked.remove(c.id));
              _refresh();
            },
          ),
      ]),
      if (zeroFee.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          Loc.t('Monthly fee not set: ${zeroFee.map((e) => e.label).join(', ')} (Classes & fees)',
              'ماہانہ فیس نہیں لکھی: ${zeroFee.map((e) => e.label).join('، ')}'),
          style: TextStyle(color: pal.amber, fontSize: 12.5),
        ),
      ],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: DateField(label: Loc.t('Issue date', 'جاری'), value: _issue, onChanged: (d) => setState(() => _issue = d))),
        const SizedBox(width: 10),
        Expanded(child: DateField(label: Loc.t('Due date', 'آخری تاریخ'), value: _due, onChanged: (d) => setState(() => _due = d))),
      ]),
      const SizedBox(height: 12),
      Text(Loc.t('Extra fee this month (optional)', 'اس مہینے اضافی فیس (اختیاری)'),
          style: TextStyle(color: pal.muted, fontWeight: FontWeight.w700)),
      for (var i = 0; i < _extra.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _extra[i].$1,
                onChanged: (_) => _refresh(),
                decoration: ThemeManager.field(Loc.t('e.g. Exam fee', 'مثلاً امتحان فیس')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _extra[i].$2,
                keyboardType: TextInputType.number,
                onChanged: (_) => _refresh(),
                decoration: ThemeManager.field(Loc.t('Amount', 'رقم')),
              ),
            ),
            IconButton(
              onPressed: () {
                final e = _extra.removeAt(i);
                setState(() {});
                e.$1.dispose();
                e.$2.dispose();
                _refresh();
              },
              icon: Icon(Icons.close, color: pal.red),
            ),
          ]),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => setState(() => _extra.add((TextEditingController(), TextEditingController()))),
          icon: Icon(Icons.add, color: pal.gold),
          label: Text(Loc.t('Add extra fee', 'اضافی فیس شامل کریں'), style: TextStyle(color: pal.gold)),
        ),
      ),
      const SizedBox(height: 6),
      PCard(
        color: pal.cardAlt,
        padding: const EdgeInsets.all(12),
        child: p == null
            ? Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: pal.gold)))
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Loc.t('${p.$1} new challans · ${Fmt.money(p.$3)}', '${p.$1} نئے چالان · ${Fmt.money(p.$3)}'),
                    style: TextStyle(color: pal.ink, fontWeight: FontWeight.w900, fontSize: 16)),
                if (p.$2 > 0)
                  Text(Loc.t('${p.$2} students already have this month\'s challan (skipped)', '${p.$2} طلبہ کا چالان پہلے بن چکا (چھوڑ دیا)'),
                      style: TextStyle(color: pal.muted, fontSize: 12)),
                Text(
                  Loc.t('Tuition (class fee − concession) + transport + extra fee. Previous dues show on the printed challan.',
                      'ٹیوشن (کلاس فیس − رعایت) + ٹرانسپورٹ + اضافی فیس۔ پچھلا بقایا پرنٹ شدہ چالان پر آتا ہے۔'),
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
              ]),
      ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        Text(_error!, style: TextStyle(color: pal.red)),
      ],
      const SizedBox(height: 14),
      GoldButton(
        label: Loc.t('Make challans', 'چالان بنائیں'),
        icon: Icons.post_add,
        busy: _busy,
        onPressed: p == null || p.$1 == 0 ? null : _go,
      ),
    ]);
  }
}

// =====================================================================================================
// Poori class par ezafi fee
// =====================================================================================================

Future<void> showClassChargeSheet(BuildContext context, List<SchoolClass> classes, {String? ym}) async {
  final head = TextEditingController();
  final amount = TextEditingController();
  final picked = <String>{};
  var due = Fmt.today().add(const Duration(days: 7));
  String? error;
  var busy = false;
  const presets = ['Exam fee', 'Annual charges', 'Books', 'Uniform', 'Sports / Trip', 'Stationery'];
  final n = await showGymSheet<int>(
    context,
    title: Loc.t('Add fee to classes', 'کلاسوں پر فیس'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in presets) ActionChip(label: Text(p), onPressed: () => setS(() => head.text = p)),
        ]),
        const SizedBox(height: 10),
        TextField(controller: head, decoration: ThemeManager.field(Loc.t('Fee name', 'فیس کا نام'), icon: Icons.label_outline)),
        const SizedBox(height: 10),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: ThemeManager.field(Loc.t('Amount per student', 'فی طالب علم رقم'), icon: Icons.payments_outlined, prefixText: '${Fmt.currency} '),
        ),
        const SizedBox(height: 10),
        DateField(label: Loc.t('Due date', 'آخری تاریخ'), value: due, onChanged: (d) => setS(() => due = d)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in classes.where((c) => c.studentCount > 0))
            FilterChip(
              selected: picked.contains(c.id),
              selectedColor: pal.goldSoft,
              checkmarkColor: pal.gold,
              label: Text('${c.label} (${c.studentCount})'),
              onSelected: (v) => setS(() => v ? picked.add(c.id) : picked.remove(c.id)),
            ),
        ]),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(error!, style: TextStyle(color: pal.red)),
        ],
        const SizedBox(height: 14),
        GoldButton(
          label: Loc.t('Add fee', 'فیس شامل کریں'),
          busy: busy,
          onPressed: () async {
            if (picked.isEmpty) {
              setS(() => error = Loc.t('Choose at least one class', 'کم از کم ایک کلاس منتخب کریں'));
              return;
            }
            setS(() => busy = true);
            try {
              final students = <Student>[];
              for (final id in picked) {
                students.addAll((await StudentRepo.summaries(classId: id)).map((e) => e.student));
              }
              final r = await ChallanRepo.addCharge(
                  students: students, head: head.text, amount: Fmt.toDouble(amount.text), dueDate: due, ym: ym);
              if (ctx.mounted) Navigator.pop(ctx, r);
            } catch (e) {
              setS(() {
                busy = false;
                error = e is ArgumentError ? '${e.message}' : '$e';
              });
            }
          },
        ),
      ]),
    ),
  );
  if (n != null && context.mounted) toast(context, Loc.t('Fee added for $n students', '$n طلبہ پر فیس لگ گئی'));
}
