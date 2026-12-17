import 'package:flutter/material.dart';

import '../app_info.dart';
import '../db/user_repository.dart';
import '../services/license_service.dart';
import '../services/session.dart';
import '../services/update_service.dart';
import '../sync/gym_sync.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'attendance_screen.dart';
import 'audit_screen.dart';
import 'challans_screen.dart';
import 'classes_screen.dart';
import 'cloud_setup_screen.dart';
import 'dashboard_screen.dart';
import 'defaulters_screen.dart';
import 'exams_screens.dart';
import 'expenses_screen.dart';
import 'fees_screen.dart';
import 'license_screen.dart';
import 'login_screen.dart';
import 'import_screen.dart';
import 'office_screens.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'staff_screens.dart';
import 'students_screen.dart';
import 'timetable_homework_screens.dart';

/// Main dhancha: phone par neeche tabs, PC / tablet par baayen taraf sidebar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  /// Kisi bhi screen se tab badalne ke liye (0 dashboard, 1 students, 2 fees, 3 attendance, 4 more).
  static final ValueNotifier<int> tab = ValueNotifier<int>(0);

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  @override
  void initState() {
    super.initState();
    HomeShell.tab.value = 0;
    // Naya update? (6 ghante mein ek dafa, chup chaap; internet na ho to kuch nahi.)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) UpdateService.checkOnStart(context);
      });
    });
  }

  List<(IconData, IconData, String)> get _items => [
        (Icons.space_dashboard_outlined, Icons.space_dashboard, Loc.t('Dashboard', 'ڈیش بورڈ')),
        (Icons.school_outlined, Icons.school, Loc.t('Students', 'طلبہ')),
        (Icons.payments_outlined, Icons.payments, Loc.t('Fees', 'فیس')),
        (Icons.fact_check_outlined, Icons.fact_check, Loc.t('Attendance', 'حاضری')),
        (Icons.grid_view_outlined, Icons.grid_view, Loc.t('More', 'مزید')),
      ];

  Widget _page(int i) {
    switch (i) {
      case 1:
        return const StudentsScreen();
      case 2:
        return const FeesScreen();
      case 3:
        return const AttendanceScreen();
      case 4:
        return const MoreScreen();
      default:
        return const DashboardScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    // License khatam / tareekh ghalat => sirf license screen (data mehfooz, backup wahan se).
    return ValueListenableBuilder<LicenseStatus>(
      valueListenable: LicenseService.status,
      builder: (context, lic, _) => lic.blocked ? const LicenseScreen(blocking: true) : _shell(context),
    );
  }

  Widget _shell(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: HomeShell.tab,
      builder: (context, index, _) {
        final body = KeyedSubtree(key: ValueKey(index), child: _page(index));
        if (isWide(context)) {
          return Scaffold(
            backgroundColor: pal.bg,
            body: Row(children: [
              _SideBar(index: index, items: _items),
              VerticalDivider(width: 1, color: pal.border),
              Expanded(child: body),
            ]),
          );
        }
        return Scaffold(
          backgroundColor: pal.bg,
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: index,
            backgroundColor: pal.card,
            indicatorColor: pal.goldSoft,
            surfaceTintColor: Colors.transparent,
            height: 66,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => HomeShell.tab.value = i,
            destinations: [
              for (final it in _items)
                NavigationDestination(
                  icon: Icon(it.$1, color: pal.muted),
                  selectedIcon: Icon(it.$2, color: pal.gold),
                  label: it.$3,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SideBar extends StatelessWidget {
  final int index;
  final List<(IconData, IconData, String)> items;
  const _SideBar({required this.index, required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      color: pal.card,
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
            child: Row(children: [
              const GymLogo(size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(GymSettings.gymName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: pal.ink, fontWeight: FontWeight.w900, fontSize: 15.5)),
                  Text(AppInfo.tagline, style: TextStyle(color: pal.gold, fontSize: 11, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
          ),
          Divider(height: 1, color: pal.border),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Material(
                color: i == index ? pal.goldSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => HomeShell.tab.value = i,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    child: Row(children: [
                      Icon(i == index ? items[i].$2 : items[i].$1, color: i == index ? pal.gold : pal.muted, size: 22),
                      const SizedBox(width: 14),
                      Text(items[i].$3,
                          style: TextStyle(
                              color: i == index ? pal.ink : pal.muted,
                              fontWeight: i == index ? FontWeight.w800 : FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: SyncBadge(expanded: true)),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Row(children: [
              Icon(Icons.account_circle_outlined, color: pal.muted, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${Session.displayName} · ${Session.roleLabel(Session.role)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Sync ka chhota nishan (tap = abhi sync).
class SyncBadge extends StatelessWidget {
  final bool expanded;
  const SyncBadge({super.key, this.expanded = false});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SyncStatus>(
        valueListenable: GymSync.instance.status,
        builder: (context, s, _) {
          final color = s.running ? pal.blue : (s.ok ? pal.green : pal.red);
          final icon = s.running ? Icons.sync : (s.ok ? Icons.cloud_done_outlined : Icons.cloud_off_outlined);
          Future<void> tap() async {
            final configured = await GymSync.isConfigured();
            if (!context.mounted) return;
            if (!configured) {
              if (Session.isAdmin) push(context, const CloudSetupScreen());
              return;
            }
            final m = await GymSync.instance.syncNow();
            if (context.mounted) toast(context, m);
          }

          if (!expanded) {
            return IconButton(tooltip: s.message, onPressed: tap, icon: Icon(icon, color: color));
          }
          return Material(
            color: pal.cardAlt,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: tap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.message.isEmpty ? Loc.t('Online sync', 'آن لائن سنک') : s.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: pal.muted, fontSize: 11.5),
                    ),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}

/// "More" — baqi saare hisse.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final ok = await confirm(context, Loc.t('Logout?', 'لاگ آؤٹ؟'), Loc.t('You will need your password to log in again.', 'دوبارہ لاگ اِن کے لیے پاس ورڈ چاہیے ہو گا۔'));
    if (!ok) return;
    await Session.clear();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <(IconData, String, String, Color, Color, VoidCallback)>[
      (Icons.receipt_long_outlined, Loc.t('Fee challans', 'فیس چالان'), Loc.t('Monthly challans · print · late fine', 'ماہانہ چالان · پرنٹ · جرمانہ'),
          pal.gold, pal.goldSoft, () => push(context, const ChallansScreen())),
      (Icons.assignment_outlined, Loc.t('Exams & results', 'امتحانات اور نتائج'), Loc.t('Marks · position · result cards', 'نمبر · پوزیشن · رزلٹ کارڈ'),
          pal.blue, pal.blueSoft, () => push(context, const ExamsScreen())),
      (Icons.edit_note, Loc.t('Homework / diary', 'ہوم ورک / ڈائری'), Loc.t('Daily diary · send to parents', 'روز کی ڈائری · والدین کو'),
          pal.green, pal.greenSoft, () => push(context, const HomeworkScreen())),
      (Icons.calendar_view_week_outlined, Loc.t('Timetable', 'ٹائم ٹیبل'), Loc.t('Periods · teachers · print', 'پیریڈ · ٹیچر · پرنٹ'),
          pal.purple, pal.purpleSoft, () => push(context, const TimetableScreen())),
      (Icons.badge_outlined, Loc.t('Staff & salary', 'اسٹاف اور تنخواہ'), Loc.t('Teachers · attendance · salary slips', 'ٹیچر · حاضری · سلپ'),
          pal.amber, pal.amberSoft, () => push(context, const StaffScreen())),
      (Icons.campaign_outlined, Loc.t('Notices', 'نوٹس'), Loc.t('Holiday, meeting — to parents on WhatsApp', 'چھٹی، میٹنگ — والدین کو واٹس ایپ'),
          pal.red, pal.redSoft, () => push(context, const NoticesScreen())),
      (Icons.contact_phone_outlined, Loc.t('Admission enquiries', 'داخلہ انکوائری'), Loc.t('Follow-ups · admit', 'فالو اپ · داخلہ'),
          pal.blue, pal.blueSoft, () => push(context, const EnquiriesScreen())),
      if (Session.canManage)
        (Icons.upload_file, Loc.t('Import students (Excel)', 'طلبہ امپورٹ (ایکسل)'), Loc.t('Bring your old register in one go', 'پرانا رجسٹر ایک ساتھ'),
            pal.gold, pal.goldSoft, () => push(context, const ImportStudentsScreen())),
      (Icons.credit_card, Loc.t('ID cards', 'آئی ڈی کارڈ'), Loc.t('Print class-wise student cards', 'کلاس وار کارڈ پرنٹ'),
          pal.green, pal.greenSoft, () => push(context, const IdCardsScreen())),
      (Icons.warning_amber_rounded, Loc.t('Defaulters', 'نادہندگان'), Loc.t('Dues list · WhatsApp reminders · print', 'بقایا فہرست · واٹس ایپ · پرنٹ'),
          pal.red, pal.redSoft, () => push(context, const DefaultersScreen())),
      (Icons.class_outlined, Loc.t('Classes & fees', 'کلاسیں اور فیس'), Loc.t('Monthly fee · sections · promote', 'ماہانہ فیس · سیکشن · اگلی کلاس'),
          pal.gold, pal.goldSoft, () => push(context, const ClassesScreen())),
      if (Session.canManage)
        (Icons.money_off_outlined, Loc.t('Expenses', 'اخراجات'), Loc.t('Salaries, rent, bills', 'تنخواہ، کرایہ، بل'),
            pal.amber, pal.amberSoft, () => push(context, const ExpensesScreen())),
      if (Session.canManage)
        (Icons.insights_outlined, Loc.t('Reports', 'رپورٹس'), Loc.t('Collection, class-wise, profit', 'وصولی، کلاس وار، منافع'),
            pal.green, pal.greenSoft, () => push(context, const ReportsScreen())),
      if (Session.isAdmin)
        (Icons.fact_check_outlined, Loc.t('Audit Log', 'آڈٹ لاگ'), Loc.t('Who deleted / refunded what', 'کس نے کیا مٹایا / واپس کیا'),
            pal.purple, pal.purpleSoft, () => push(context, const AuditScreen())),
      (Icons.settings_outlined, Loc.t('Settings', 'سیٹنگز'), Loc.t('School profile, challan, backup, sync', 'اسکول پروفائل، چالان، بیک اپ، سنک'),
          pal.muted, pal.cardAlt, () => push(context, const SettingsScreen())),
    ];
    final cols = MediaQuery.sizeOf(context).width >= 1100 ? 3 : (MediaQuery.sizeOf(context).width >= 600 ? 2 : 1);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('More', 'مزید'), actions: const [SyncBadge(), SizedBox(width: 6)]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: cols == 1 ? 4.2 : 3.2,
          children: [
            for (final t in tiles)
              PCard(
                onTap: t.$6,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: t.$5, borderRadius: BorderRadius.circular(14)),
                    child: Icon(t.$1, color: t.$4),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                      Text(t.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
                    ]),
                  ),
                  Icon(Icons.chevron_right, color: pal.muted),
                ]),
              ),
          ],
        ),
        const SizedBox(height: 18),
        PCard(
          child: Row(children: [
            Icon(Icons.account_circle, color: pal.gold, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Session.displayName, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                Text(Session.roleLabel(Session.role), style: TextStyle(color: pal.muted, fontSize: 12)),
              ]),
            ),
            OutlinedButton.icon(
              onPressed: () => _logout(context),
              icon: Icon(Icons.logout, color: pal.red),
              label: Text(Loc.t('Logout', 'لاگ آؤٹ'), style: TextStyle(color: pal.red)),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text('${AppInfo.appName} · ${AppInfo.business}',
              style: TextStyle(color: pal.muted, fontSize: 12)),
        ),
      ]),
    );
  }
}
