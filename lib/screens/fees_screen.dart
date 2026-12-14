import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'challans_screen.dart';
import 'defaulters_screen.dart';
import 'fee_sheets.dart';
import 'home_shell.dart';

/// Fee counter: student dhoond kar fee lo + aaj / is mahine ki wasooli.
class FeesScreen extends StatefulWidget {
  const FeesScreen({super.key});

  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> with AutoRefresh {
  final _q = TextEditingController();
  List<StudentSummary> _found = [];
  List<Payment> _pays = [];
  String _period = 'today';
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() {
    _load();
    if (_q.text.trim().isNotEmpty) _search(_q.text);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  (String, String) get _range {
    final t = Fmt.today();
    switch (_period) {
      case 'yesterday':
        final y = Fmt.ymd(t.subtract(const Duration(days: 1)));
        return (y, y);
      case 'month':
        return monthRange(ymOf(t));
      default:
        final d = Fmt.ymd(t);
        return (d, d);
    }
  }

  Future<void> _load() async {
    final (f, to) = _range;
    final l = await PaymentRepo.between(f, to);
    if (mounted) setState(() => _pays = l);
  }

  Future<void> _search(String t) async {
    final n = ++_seq;
    final r = await StudentRepo.search(t, limit: 12);
    if (mounted && n == _seq) setState(() => _found = r);
  }

  @override
  Widget build(BuildContext context) {
    final total = _pays.fold<double>(0, (a, p) => a + p.amount);
    final byMethod = <String, double>{};
    for (final p in _pays) {
      byMethod[p.method] = (byMethod[p.method] ?? 0) + p.amount;
    }
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Fee collection', 'فیس وصولی'), actions: const [SyncBadge(), SizedBox(width: 6)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        TextField(
          controller: _q,
          onChanged: (t) {
            setState(() {});
            _search(t);
          },
          decoration: ThemeManager.field(Loc.t('Find student: name, Adm. No, father, phone', 'طالب علم: نام، داخلہ نمبر، والد، فون'),
              icon: Icons.search,
              suffix: _q.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _q.clear();
                        _found = [];
                      }),
                    )),
        ),
        if (_q.text.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          if (_found.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(Loc.t('No student found', 'کوئی طالب علم نہیں ملا'), textAlign: TextAlign.center, style: TextStyle(color: pal.muted)),
            )
          else
            PCard(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Column(children: [
                for (final s in _found)
                  StudentTile(
                    s: s,
                    onTap: () => showReceiveFeeSheet(context, s),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      DuesPill(s),
                      const SizedBox(width: 6),
                      Icon(Icons.payments_outlined, color: pal.gold),
                    ]),
                  ),
              ]),
            ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _quick(Icons.receipt_long_outlined, Loc.t('Monthly challans', 'ماہانہ چالان'), () => push(context, const ChallansScreen())),
          _quick(Icons.warning_amber_rounded, Loc.t('Defaulters', 'نادہندگان'), () => push(context, const DefaultersScreen())),
        ]),
        SectionTitle(
          Loc.t('Received', 'وصولی'),
          trailing: Text(Fmt.money(total), style: TextStyle(color: pal.gold, fontWeight: FontWeight.w900, fontSize: 16)),
        ),
        ChoiceChips<String>(
          options: [
            ('today', Loc.t('Today', 'آج')),
            ('yesterday', Loc.t('Yesterday', 'کل')),
            ('month', Loc.t('This month', 'یہ مہینہ')),
          ],
          value: _period,
          onChanged: (v) {
            _period = v;
            _load();
          },
        ),
        if (byMethod.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final e in byMethod.entries) Pill('${e.key}: ${Fmt.number(e.value)}', color: pal.ink, soft: pal.cardAlt),
          ]),
        ],
        const SizedBox(height: 8),
        if (_pays.isEmpty)
          PCard(child: Text(Loc.t('No fee received in this period', 'اس دوران کوئی فیس وصول نہیں ہوئی'), style: TextStyle(color: pal.muted)))
        else
          PCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final p in _pays)
                ListTile(
                  dense: true,
                  onTap: () => showPaymentOptions(context, p),
                  leading: CircleAvatar(
                    radius: 17,
                    backgroundColor: p.isRefund ? pal.amberSoft : pal.greenSoft,
                    child: Icon(p.isRefund ? Icons.undo : Icons.south_west, size: 17, color: p.isRefund ? pal.amber : pal.green),
                  ),
                  title: Text(p.studentName, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    '${p.receiptNo} · ${p.className}${_period == 'month' ? ' · ${Fmt.date(p.paidOn)}' : ''}${p.note.isEmpty ? '' : ' · ${p.note}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pal.muted, fontSize: 12),
                  ),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(Fmt.money(p.amount), style: TextStyle(color: p.isRefund ? pal.amber : pal.ink, fontWeight: FontWeight.w800)),
                    Text(p.method, style: TextStyle(color: pal.muted, fontSize: 11)),
                  ]),
                ),
            ]),
          ),
        if (!Perm.canManage)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(Loc.t('Refund / delete: ask the manager or owner.', 'واپسی / مٹانا: مینیجر یا مالک سے کہیں۔'),
                textAlign: TextAlign.center, style: TextStyle(color: pal.muted, fontSize: 12)),
          ),
      ]),
    );
  }

  Widget _quick(IconData icon, String label, VoidCallback onTap) => PCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: pal.gold, size: 20),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right, color: pal.muted, size: 18),
        ]),
      );
}
