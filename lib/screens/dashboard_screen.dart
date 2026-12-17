import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../db/user_repository.dart';
import '../models/models.dart';
import '../services/session.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import '../widgets/watermark.dart';
import 'challans_screen.dart';
import 'classes_screen.dart';
import 'defaulters_screen.dart';
import 'fee_sheets.dart';
import 'import_screen.dart';
import 'home_shell.dart';
import 'license_screen.dart';
import 'office_screens.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'staff_screens.dart';
import 'student_form_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with AutoRefresh {
  DashboardStats? _s;
  bool _noFees = false;
  bool _anyClassFee = false;
  int _staff = 0;
  bool _setupHidden = true;
  (int, int, int, int) _att = (0, 0, 0, 0);
  int _enquiries = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final s = await ReportRepo.dashboard();
    final classes = await ClassRepo.all(activeOnly: true);
    final att = await AttendanceRepo.todayStats();
    final enq = await EnquiryRepo.dueCount();
    final staff = (await StaffRepo.all()).length;
    final hidden = (await SharedPreferences.getInstance()).getBool('setup_hidden') ?? false;
    if (mounted) {
      setState(() {
        _att = att;
        _enquiries = enq;
        _s = s;
        _noFees = classes.isNotEmpty && classes.every((c) => c.monthlyFee <= 0);
        _anyClassFee = classes.any((c) => c.monthlyFee > 0);
        _staff = staff;
        _setupHidden = hidden;
      });
    }
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return Loc.t('Good morning', 'صبح بخیر');
    if (h < 17) return Loc.t('Good afternoon', 'سلام');
    return Loc.t('Good evening', 'شام بخیر');
  }

  Future<void> _collect() async {
    final s = await pickStudent(context);
    if (s == null || !mounted) return;
    await showReceiveFeeSheet(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: pal.bg,
      body: Stack(children: [
        SafeArea(
          child: s == null
              ? Center(child: CircularProgressIndicator(color: pal.gold))
              : RefreshIndicator(
                  color: pal.gold,
                  onRefresh: _load,
                  child: LayoutBuilder(builder: (context, box) {
                    final wide = box.maxWidth >= 1100;
                    final left = <Widget>[
                      if (Session.canManage && !_setupHidden) _setup(s),
                      if (_noFees && Session.canManage) ...[
                        const SizedBox(height: 12),
                        _todo(Icons.settings_suggest_outlined, pal.amber,
                            Loc.t('Set monthly fee of each class first', 'پہلے ہر کلاس کی ماہانہ فیس لکھیں'),
                            () => push(context, const ClassesScreen())),
                      ],
                      if (!s.monthGenerated && s.activeStudents > 0 && Session.canManage) ...[
                        const SizedBox(height: 12),
                        _todo(Icons.post_add, pal.blue,
                            Loc.t("${Fmt.monthLabel(Fmt.today())} challans not made yet", '${Fmt.monthLabel(Fmt.today())} کے چالان ابھی نہیں بنے'),
                            () => push(context, const ChallansScreen())),
                      ],
                      if (_att.$4 > 0 && s.activeStudents > 0 && Fmt.today().weekday != DateTime.sunday) ...[
                        const SizedBox(height: 12),
                        _todo(Icons.fact_check_outlined, pal.amber,
                            Loc.t('Attendance not marked in ${_att.$4} class(es) today', 'آج ${_att.$4} کلاس(وں) کی حاضری نہیں لگی'),
                            () => HomeShell.tab.value = 3),
                      ],
                      if (_enquiries > 0) ...[
                        const SizedBox(height: 12),
                        _todo(Icons.contact_phone_outlined, pal.blue,
                            Loc.t('$_enquiries admission enquiry follow-up(s) due', '$_enquiries داخلہ انکوائری فالو اپ'),
                            () => push(context, const EnquiriesScreen())),
                      ],
                      SectionTitle(Loc.t('This month', 'یہ مہینہ')),
                      _stats(s),
                    ];
                    final right = <Widget>[
                      SectionTitle(
                        Loc.t('Latest receipts', 'تازہ رسیدیں'),
                        trailing: TextButton(
                          onPressed: () => HomeShell.tab.value = 2,
                          child: Text(Loc.t('See all', 'سب دیکھیں'), style: TextStyle(color: pal.gold)),
                        ),
                      ),
                      if (s.recent.isEmpty)
                        PCard(
                          child: Row(children: [
                            Icon(Icons.receipt_long_outlined, color: pal.muted),
                            const SizedBox(width: 12),
                            Expanded(child: Text(Loc.t('No fee received yet', 'ابھی کوئی فیس وصول نہیں ہوئی'), style: TextStyle(color: pal.muted))),
                          ]),
                        )
                      else
                        PCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(children: [for (final p in s.recent) _payRow(p)]),
                        ),
                    ];
                    return ListView(padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, wide ? 24 : 16, 24), children: [
                      const LicenseBanner(),
                      _hero(s),
                      if (wide)
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
                          const SizedBox(width: 20),
                          Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
                        ])
                      else ...[
                        ...left,
                        ...right,
                      ],
                    ]);
                  }),
                ),
        ),
        const Positioned.fill(child: GymWatermark()),
      ]),
    );
  }

  Widget _hero(DashboardStats s) => HeroHeader(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_greeting()}, ${Session.displayName.isEmpty ? '' : Session.displayName.split(' ').first}',
                    style: TextStyle(color: pal.gold, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                const SizedBox(height: 4),
                Text(GymSettings.schoolName.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pal.onHeader, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2)),
                const SizedBox(height: 2),
                Text(Fmt.dateOf(DateTime.now()), style: TextStyle(color: pal.onHeader.withValues(alpha: 0.6), fontSize: 12.5)),
              ]),
            ),
            const SyncBadge(),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            _heroNumber(Fmt.number(s.activeStudents), Loc.t('Students', 'طلبہ')),
            _heroNumber(Fmt.number(s.today), Loc.t("Today's fee", 'آج کی فیس')),
            _heroNumber(Fmt.number(s.totalDues), Loc.t('Total dues', 'کل بقایا')),
          ]),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            _heroAction(Icons.payments_outlined, Loc.t('Receive fee', 'فیس وصول'), _collect),
            _heroAction(Icons.person_add_alt_1, Loc.t('New admission', 'نیا داخلہ'), () => push(context, const StudentFormScreen())),
            if (Session.canManage)
              _heroAction(Icons.receipt_long_outlined, Loc.t('Challans', 'چالان'), () => push(context, const ChallansScreen())),
            _heroAction(Icons.fact_check_outlined, Loc.t('Attendance', 'حاضری'), () => HomeShell.tab.value = 3),
            _heroAction(Icons.warning_amber_rounded, Loc.t('Defaulters', 'نادہندگان'), () => push(context, const DefaultersScreen())),
          ]),
        ]),
      );

  Widget _stats(DashboardStats s) {
    final pct = s.monthBilled > 0 ? (s.month / s.monthBilled * 100).clamp(0, 999).round() : 0;
    final cards = [
      StatCard(
        icon: Icons.account_balance_wallet_outlined,
        label: Loc.t('Collected this month', 'اس مہینے وصولی'),
        value: Fmt.money(s.month),
        color: pal.green,
        soft: pal.greenSoft,
        hint: s.monthBilled > 0 ? Loc.t('$pct% of ${Fmt.number(s.monthBilled)} billed', '${Fmt.number(s.monthBilled)} میں سے $pct%') : null,
        onTap: Session.canManage ? () => push(context, const ReportsScreen()) : null,
      ),
      StatCard(
        icon: Icons.receipt_long_outlined,
        label: Loc.t('Billed this month', 'اس مہینے کا بل'),
        value: Fmt.money(s.monthBilled),
        color: pal.gold,
        soft: pal.goldSoft,
        onTap: () => push(context, const ChallansScreen()),
      ),
      StatCard(
        icon: Icons.warning_amber_rounded,
        label: Loc.t('Defaulters', 'نادہندگان'),
        value: Fmt.number(s.defaulters),
        color: pal.red,
        soft: pal.redSoft,
        hint: Fmt.money(s.totalDues),
        onTap: () => push(context, const DefaultersScreen()),
      ),
      StatCard(
        icon: Icons.fact_check_outlined,
        label: Loc.t('Attendance today', 'آج کی حاضری'),
        value: _att.$1 == 0 ? '-' : '${(_att.$2 * 100 / _att.$1).round()}%',
        color: pal.green,
        soft: pal.greenSoft,
        hint: _att.$1 == 0 ? Loc.t('Not marked yet', 'ابھی نہیں لگی') : Loc.t('Absent ${_att.$3}', 'غیر حاضر ${_att.$3}'),
        onTap: () => HomeShell.tab.value = 3,
      ),
      StatCard(
        icon: Icons.today_outlined,
        label: Loc.t("Today's receipts", 'آج کی رسیدیں'),
        value: Fmt.number(s.todayReceipts),
        color: pal.blue,
        soft: pal.blueSoft,
        hint: Fmt.money(s.today),
        onTap: () => HomeShell.tab.value = 2,
      ),
      if (Session.canManage)
        StatCard(
          icon: Icons.money_off_outlined,
          label: Loc.t('Expenses this month', 'اس مہینے اخراجات'),
          value: Fmt.money(s.monthExpenses),
          color: pal.amber,
          soft: pal.amberSoft,
          onTap: () => push(context, const ReportsScreen()),
        ),
      StatCard(
        icon: Icons.class_outlined,
        label: Loc.t('Classes', 'کلاسیں'),
        value: Fmt.number(s.classes),
        color: pal.purple,
        soft: pal.purpleSoft,
        onTap: () => push(context, const ClassesScreen()),
      ),
    ];
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 700 ? 3 : 2;
      final w = (box.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final c in cards) SizedBox(width: w, child: c)]);
    });
  }

  Widget _payRow(Payment p) => ListTile(
        dense: true,
        onTap: () => showPaymentOptions(context, p),
        leading: MemberAvatar(memberId: p.studentId, name: p.studentName, hasPhoto: false, size: 36),
        title: Text(p.studentName, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
        subtitle: Text('${p.className} · ${Fmt.date(p.paidOn)}', style: TextStyle(color: pal.muted, fontSize: 12)),
        trailing: Text(Fmt.money(p.amount), style: TextStyle(color: p.isRefund ? pal.amber : pal.green, fontWeight: FontWeight.w800)),
      );

  /// Naye school ke liye pehle qadam (sab ho jayein to khud chhup jata hai).
  Widget _setup(DashboardStats s) {
    final steps = <(bool, IconData, String, VoidCallback)>[
      (GymSettings.schoolName != 'My School' && GymSettings.gymPhone.isNotEmpty, Icons.school_outlined,
          Loc.t('School name, phone & logo (Settings)', 'اسکول کا نام، فون اور لوگو (سیٹنگز)'), () => push(context, const SettingsScreen())),
      (_anyClassFee, Icons.class_outlined, Loc.t('Monthly fee of each class', 'ہر کلاس کی ماہانہ فیس'), () => push(context, const ClassesScreen())),
      (s.activeStudents > 0, Icons.group_add_outlined, Loc.t('Add students (or import from Excel)', 'طلبہ شامل کریں (یا ایکسل سے)'),
          () => push(context, const ImportStudentsScreen())),
      (s.monthGenerated, Icons.post_add, Loc.t("Make this month's fee challans", 'اس مہینے کے فیس چالان'), () => push(context, const ChallansScreen())),
      (_staff > 0, Icons.badge_outlined, Loc.t('Add teachers & staff', 'ٹیچر اور اسٹاف شامل کریں'), () => push(context, const StaffScreen())),
    ];
    final done = steps.where((e) => e.$1).length;
    if (done == steps.length) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: PCard(
        borderColor: pal.gold.withValues(alpha: 0.6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.rocket_launch_outlined, color: pal.gold),
            const SizedBox(width: 8),
            Expanded(
              child: Text(Loc.t('Getting started  ($done/${steps.length})', 'شروعات  ($done/${steps.length})'),
                  style: TextStyle(color: pal.ink, fontWeight: FontWeight.w900)),
            ),
            IconButton(
              tooltip: Loc.t('Hide', 'چھپائیں'),
              icon: Icon(Icons.close, color: pal.muted, size: 18),
              onPressed: () async {
                (await SharedPreferences.getInstance()).setBool('setup_hidden', true);
                if (mounted) setState(() => _setupHidden = true);
              },
            ),
          ]),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: done / steps.length, minHeight: 6, backgroundColor: pal.cardAlt, color: pal.gold),
          ),
          const SizedBox(height: 6),
          for (final (ok, icon, text, onTap) in steps)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              onTap: ok ? null : onTap,
              leading: Icon(ok ? Icons.check_circle : icon, color: ok ? pal.green : pal.gold),
              title: Text(text,
                  style: TextStyle(
                      color: ok ? pal.muted : pal.ink, fontWeight: ok ? FontWeight.w500 : FontWeight.w700, decoration: ok ? TextDecoration.lineThrough : null)),
              trailing: ok ? null : Icon(Icons.chevron_right, color: pal.muted),
            ),
        ]),
      ),
    );
  }

  Widget _todo(IconData icon, Color color, String text, VoidCallback onTap) => PCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderColor: color.withValues(alpha: 0.5),
        onTap: onTap,
        child: Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700))),
          Icon(Icons.chevron_right, color: pal.muted, size: 18),
        ]),
      );

  Widget _heroNumber(String v, String label) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(v, style: TextStyle(color: pal.onHeader, fontSize: 26, fontWeight: FontWeight.w900)),
          ),
          Text(label, style: TextStyle(color: pal.onHeader.withValues(alpha: 0.6), fontSize: 12)),
        ]),
      );

  Widget _heroAction(IconData icon, String label, VoidCallback onTap) => Material(
        color: pal.gold,
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: pal.onGold),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: pal.onGold, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
          ),
        ),
      );
}
