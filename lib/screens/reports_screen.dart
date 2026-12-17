import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/csv_io.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'expenses_screen.dart';

/// Wasooli, kharche, munafa; class-wise aur 6 mahine ka rujhan.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with AutoRefresh {
  String _period = 'month';
  DateTime _from = DateTime.utc(Fmt.today().year, Fmt.today().month, 1);
  DateTime _to = Fmt.today();
  CollectionReport? _r;
  List<(String, double, double)> _trend = [];
  List<(String, int, double, double)> _classes = [];

  @override
  void initState() {
    super.initState();
    _setPeriod('month');
  }

  @override
  void onDataChanged() => _load();

  void _setPeriod(String p) {
    final t = Fmt.today();
    _period = p;
    switch (p) {
      case 'last':
        final f = Fmt.addMonths(DateTime.utc(t.year, t.month, 1), -1);
        _from = f;
        _to = DateTime.utc(f.year, f.month + 1, 0);
        break;
      case 'year':
        _from = DateTime.utc(t.year, 1, 1);
        _to = t;
        break;
      case 'today':
        _from = t;
        _to = t;
        break;
      case 'custom':
        break;
      default:
        _from = DateTime.utc(t.year, t.month, 1);
        _to = t;
    }
    _load();
  }

  Future<void> _load() async {
    final r = await ReportRepo.collection(Fmt.ymd(_from), Fmt.ymd(_to));
    final tr = await ReportRepo.trend(6);
    final cl = await ReportRepo.classSummary(ymOf(Fmt.today()));
    if (!mounted) return;
    setState(() {
      _r = r;
      _trend = tr;
      _classes = cl;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Reports', 'رپورٹس'), subtitle: '${Fmt.dateOf(_from)} – ${Fmt.dateOf(_to)}', actions: [
        PopupMenuButton<String>(
          color: pal.card,
          icon: Icon(Icons.table_view_outlined, color: pal.gold),
          tooltip: Loc.t('Excel (CSV)', 'ایکسل (CSV)'),
          onSelected: (v) async {
            try {
              final m = v == 'fees'
                  ? await CsvExports.collection(Fmt.ymd(_from), Fmt.ymd(_to))
                  : await CsvExports.expenses(Fmt.ymd(_from), Fmt.ymd(_to));
              if (context.mounted) toast(context, m);
            } catch (e) {
              if (context.mounted) toast(context, '$e');
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'fees', child: Text(Loc.t('Fee collection (CSV)', 'فیس وصولی (CSV)'))),
            PopupMenuItem(value: 'exp', child: Text(Loc.t('Expenses (CSV)', 'اخراجات (CSV)'))),
          ],
        ),
        IconButton(
          tooltip: Loc.t('Expenses', 'اخراجات'),
          onPressed: () => push(context, const ExpensesScreen()),
          icon: Icon(Icons.receipt_long_outlined, color: pal.gold),
        ),
      ]),
      body: r == null
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              ChoiceChips<String>(
                options: [
                  ('today', Loc.t('Today', 'آج')),
                  ('month', Loc.t('This month', 'یہ مہینہ')),
                  ('last', Loc.t('Last month', 'پچھلا مہینہ')),
                  ('year', Loc.t('This year', 'یہ سال')),
                  ('custom', Loc.t('Custom', 'اپنی مرضی')),
                ],
                value: _period,
                onChanged: _setPeriod,
              ),
              if (_period == 'custom') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: DateField(label: Loc.t('From', 'سے'), value: _from, onChanged: (d) {
                    _from = d;
                    _load();
                  })),
                  const SizedBox(width: 10),
                  Expanded(child: DateField(label: Loc.t('To', 'تک'), value: _to, onChanged: (d) {
                    _to = d;
                    _load();
                  })),
                ]),
              ],
              SectionTitle(Loc.t('Summary', 'خلاصہ')),
              LayoutBuilder(builder: (context, box) {
                final cols = box.maxWidth >= 700 ? 3 : 2;
                final w = (box.maxWidth - (cols - 1) * 10) / cols;
                final cards = [
                  StatCard(icon: Icons.payments_outlined, label: Loc.t('Fee collected', 'فیس وصولی'), value: Fmt.money(r.gross),
                      color: pal.green, soft: pal.greenSoft, hint: Loc.t('${r.payments.where((p) => !p.isRefund).length} receipts', '${r.payments.where((p) => !p.isRefund).length} رسیدیں')),
                  StatCard(icon: Icons.receipt_long_outlined, label: Loc.t('Fee billed', 'فیس کا بل'), value: Fmt.money(r.billed),
                      color: pal.gold, soft: pal.goldSoft),
                  if (r.refunds > 0)
                    StatCard(icon: Icons.undo, label: Loc.t('Refunds', 'واپسی'), value: Fmt.money(r.refunds), color: pal.amber, soft: pal.amberSoft),
                  StatCard(icon: Icons.money_off_outlined, label: Loc.t('Expenses', 'اخراجات'), value: Fmt.money(r.expenses),
                      color: pal.red, soft: pal.redSoft, onTap: () => push(context, const ExpensesScreen())),
                  StatCard(icon: Icons.trending_up, label: Loc.t('Net (fee − expenses)', 'خالص (فیس − خرچ)'), value: Fmt.money(r.profit),
                      color: r.profit >= 0 ? pal.green : pal.red, soft: r.profit >= 0 ? pal.greenSoft : pal.redSoft),
                ];
                return Wrap(spacing: 10, runSpacing: 10, children: [for (final c in cards) SizedBox(width: w, child: c)]);
              }),
              if (_trend.isNotEmpty) ...[
                SectionTitle(Loc.t('Last 6 months (billed vs collected)', 'پچھلے 6 مہینے (بل بمقابلہ وصولی)')),
                PCard(child: _TrendBars(_trend)),
              ],
              if (r.byMethod.isNotEmpty) ...[
                SectionTitle(Loc.t('By payment method', 'ادائیگی کے طریقے')),
                PCard(child: Column(children: [for (final e in _sorted(r.byMethod)) _bar(e.key, e.value, r.net, pal.green)])),
              ],
              if (r.byClass.isNotEmpty) ...[
                SectionTitle(Loc.t('Collected by class', 'کلاس وار وصولی')),
                PCard(child: Column(children: [for (final e in _sorted(r.byClass)) _bar(e.key, e.value, r.net, pal.gold)])),
              ],
              if (r.byExpense.isNotEmpty) ...[
                SectionTitle(Loc.t('Expenses by category', 'اخراجات کی تفصیل')),
                PCard(child: Column(children: [for (final e in _sorted(r.byExpense)) _bar(e.key, e.value, r.expenses, pal.red)])),
              ],
              if (_classes.isNotEmpty) ...[
                SectionTitle(Loc.t('Classes — ${Fmt.monthLabel(Fmt.today())}', 'کلاسیں — ${Fmt.monthLabel(Fmt.today())}')),
                PCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Column(children: [
                    Row(children: [
                      Expanded(flex: 3, child: Text(Loc.t('Class', 'کلاس'), style: _head)),
                      Expanded(child: Text(Loc.t('Students', 'طلبہ'), style: _head, textAlign: TextAlign.end)),
                      Expanded(flex: 2, child: Text(Loc.t('Billed', 'بل'), style: _head, textAlign: TextAlign.end)),
                      Expanded(flex: 2, child: Text(Loc.t('Dues', 'بقایا'), style: _head, textAlign: TextAlign.end)),
                    ]),
                    Divider(color: pal.border),
                    for (final c in _classes)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Expanded(flex: 3, child: Text(c.$1, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700))),
                          Expanded(child: Text('${c.$2}', textAlign: TextAlign.end, style: TextStyle(color: pal.ink))),
                          Expanded(flex: 2, child: Text(Fmt.number(c.$3), textAlign: TextAlign.end, style: TextStyle(color: pal.ink))),
                          Expanded(
                            flex: 2,
                            child: Text(Fmt.number(c.$4),
                                textAlign: TextAlign.end, style: TextStyle(color: c.$4 > 0 ? pal.red : pal.green, fontWeight: FontWeight.w700)),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ],
            ]),
    );
  }

  TextStyle get _head => TextStyle(color: pal.muted, fontSize: 12, fontWeight: FontWeight.w700);

  List<MapEntry<String, double>> _sorted(Map<String, double> m) => m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

  Widget _bar(String label, double v, double total, Color color) {
    final f = total <= 0 ? 0.0 : (v / total).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600))),
          Text(Fmt.money(v), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: f, minHeight: 7, backgroundColor: pal.cardAlt, color: color),
        ),
      ]),
    );
  }
}

class _TrendBars extends StatelessWidget {
  final List<(String, double, double)> data;
  const _TrendBars(this.data);

  @override
  Widget build(BuildContext context) {
    final maxV = data.fold<double>(1, (a, e) => [a, e.$2, e.$3].reduce((x, y) => x > y ? x : y));
    return Column(children: [
      SizedBox(
        height: 150,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final e in data)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: _col(e.$2 / maxV, pal.gold.withValues(alpha: 0.45))),
                  const SizedBox(width: 3),
                  Expanded(child: _col(e.$3 / maxV, pal.green)),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        for (final e in data)
          Expanded(
            child: Text(Challan.monthLabel(e.$1).split(' ').first,
                textAlign: TextAlign.center, style: TextStyle(color: pal.muted, fontSize: 11)),
          ),
      ]),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _legend(pal.gold.withValues(alpha: 0.45), Loc.t('Billed', 'بل')),
        const SizedBox(width: 16),
        _legend(pal.green, Loc.t('Collected', 'وصولی')),
      ]),
    ]);
  }

  Widget _col(double f, Color c) => FractionallySizedBox(
        heightFactor: f.clamp(0.02, 1.0).toDouble(),
        alignment: Alignment.bottomCenter,
        child: Container(decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
      );

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(t, style: TextStyle(color: pal.muted, fontSize: 12)),
      ]);
}
