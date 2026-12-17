import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../services/messaging.dart';
import '../services/pdf_more.dart';
import '../services/pdf_service.dart';
import '../services/perm.dart';
import '../services/photo_service.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/contact_pick_button.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'attendance_screen.dart' show attColor;

String _err(Object e) => e is ArgumentError ? '${e.message}' : '$e';

/// Staff ki tasveer (lazy, cache).
class StaffAvatar extends StatelessWidget {
  final Staff s;
  final double size;
  const StaffAvatar(this.s, {super.key, this.size = 42});

  static final Map<String, String?> _cache = {};

  @override
  Widget build(BuildContext context) {
    final initials = s.name.trim().isEmpty ? '?' : s.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: pal.goldSoft,
      child: Text(initials, style: TextStyle(color: pal.gold, fontWeight: FontWeight.w800, fontSize: size * 0.36)),
    );
    if (!s.hasPhoto) return fallback;
    return FutureBuilder<String?>(
      future: _cache.containsKey(s.id) ? Future.value(_cache[s.id]) : StaffRepo.photo(s.id).then((v) => _cache[s.id] = v),
      builder: (_, snap) {
        final b = snap.data;
        if (b == null) return fallback;
        return ClipOval(child: Image.memory(base64Decode(b), width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true));
      },
    );
  }
}

// =====================================================================================================
// Staff list
// =====================================================================================================

class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> with AutoRefresh {
  List<Staff> _list = [];
  bool _showLeft = false;
  bool _loading = true;
  Set<String> _paid = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final l = await StaffRepo.all(status: _showLeft ? 'left' : 'active');
    final paid = Perm.canSalary ? (await SalaryRepo.ofMonth(ymOf(Fmt.today()))).map((e) => e.staffId).toSet() : <String>{};
    if (mounted) {
      setState(() {
        _list = l;
        _paid = paid;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final payroll = _list.fold<double>(0, (a, s) => a + s.salary);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Staff', 'اسٹاف'),
          subtitle: Perm.canSalary
              ? Loc.t('${_list.length} · payroll ${Fmt.money(payroll)} / month', '${_list.length} · تنخواہیں ${Fmt.money(payroll)} ماہانہ')
              : null,
          actions: [
            IconButton(
              tooltip: Loc.t('Staff attendance', 'اسٹاف حاضری'),
              onPressed: () => push(context, const StaffAttendanceScreen()),
              icon: Icon(Icons.how_to_reg_outlined, color: pal.gold),
            ),
            if (Perm.canSalary)
              IconButton(
                tooltip: Loc.t('Salary sheet', 'تنخواہ شیٹ'),
                onPressed: () => push(context, const SalarySheetScreen()),
                icon: Icon(Icons.account_balance_wallet_outlined, color: pal.gold),
              ),
          ]),
      floatingActionButton: Perm.canStaff
          ? FloatingActionButton.extended(
              backgroundColor: pal.gold,
              foregroundColor: pal.onGold,
              onPressed: () => push(context, const StaffFormScreen()),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(Loc.t('Add staff', 'اسٹاف شامل')),
            )
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
              ChoiceChips<bool>(
                options: [(false, Loc.t('Working', 'کام پر')), (true, Loc.t('Left', 'چھوڑ گئے'))],
                value: _showLeft,
                onChanged: (v) {
                  _showLeft = v;
                  _load();
                },
              ),
              const SizedBox(height: 10),
              if (_list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: EmptyState(icon: Icons.badge_outlined, title: Loc.t('No staff yet', 'ابھی کوئی اسٹاف نہیں')),
                ),
              for (final s in _list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PCard(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    onTap: () => push(context, StaffProfileScreen(staffId: s.id)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      leading: StaffAvatar(s),
                      title: Text(s.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                      subtitle: Text([s.designation, if (s.subject.isNotEmpty) s.subject, s.code].join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.muted, fontSize: 12)),
                      trailing: Perm.canSalary && s.isActive
                          ? (_paid.contains(s.id)
                              ? Pill(Loc.t('Paid', 'ادا'), color: pal.green, soft: pal.greenSoft, icon: Icons.check)
                              : Pill(Fmt.money(s.salary), color: pal.ink, soft: pal.cardAlt))
                          : null,
                    ),
                  ),
                ),
            ]),
    );
  }
}

// =====================================================================================================
// Staff form
// =====================================================================================================

class StaffFormScreen extends StatefulWidget {
  final Staff? staff;
  const StaffFormScreen({super.key, this.staff});

  @override
  State<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends State<StaffFormScreen> {
  final _name = TextEditingController();
  final _father = TextEditingController();
  final _code = TextEditingController();
  final _subject = TextEditingController();
  final _phone = TextEditingController();
  final _cnic = TextEditingController();
  final _address = TextEditingController();
  final _qual = TextEditingController();
  final _salary = TextEditingController();
  final _notes = TextEditingController();
  String _designation = 'Teacher';
  String? _classId;
  DateTime _join = Fmt.today();
  List<SchoolClass> _classes = [];
  String? _photo;
  bool _removePhoto = false;
  bool _busy = false;

  bool get _editing => widget.staff != null;

  @override
  void initState() {
    super.initState();
    final s = widget.staff;
    if (s != null) {
      _name.text = s.name;
      _father.text = s.fatherName;
      _code.text = s.code;
      _subject.text = s.subject;
      _phone.text = s.phone;
      _cnic.text = s.cnic;
      _address.text = s.address;
      _qual.text = s.qualification;
      _salary.text = s.salary > 0 ? s.salary.toStringAsFixed(0) : '';
      _notes.text = s.notes;
      _designation = StaffRepo.designations.contains(s.designation) ? s.designation : 'Other';
      _classId = s.classId;
      _join = Fmt.parseYmd(s.joinDate) ?? Fmt.today();
    } else {
      StaffRepo.nextCode().then((c) {
        if (mounted && _code.text.isEmpty) setState(() => _code.text = c);
      });
    }
    ClassRepo.all(activeOnly: true).then((l) {
      if (mounted) setState(() => _classes = l);
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _father, _code, _subject, _phone, _cnic, _address, _qual, _salary, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final s = Staff(
      id: widget.staff?.id ?? '',
      code: _code.text,
      name: _name.text,
      fatherName: _father.text,
      designation: _designation,
      subject: _subject.text,
      phone: _phone.text,
      cnic: _cnic.text,
      address: _address.text,
      qualification: _qual.text,
      joinDate: Fmt.ymd(_join),
      salary: Fmt.toDouble(_salary.text),
      classId: _classId,
      status: widget.staff?.status ?? 'active',
      leftOn: widget.staff?.leftOn,
      notes: _notes.text,
    );
    try {
      if (_editing) {
        await StaffRepo.save(s, photo: _photo, removePhoto: _removePhoto);
        StaffAvatar._cache.remove(s.id);
      } else {
        await StaffRepo.create(s, photo: _photo);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, _err(e));
      }
    }
  }

  Widget _f(TextEditingController c, String label, IconData icon, {TextInputType? type, Widget? suffix, String? prefix, int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: type,
          maxLines: lines,
          textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
          decoration: ThemeManager.field(label, icon: icon, suffix: suffix, prefixText: prefix),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(_editing ? Loc.t('Edit staff', 'اسٹاف میں تبدیلی') : Loc.t('New staff', 'نیا اسٹاف')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Center(
              child: GestureDetector(
                onTap: () async {
                  final b = await PhotoService.pick(ImageSource.gallery);
                  if (b != null) {
                    setState(() {
                      _photo = b;
                      _removePhoto = false;
                    });
                  }
                },
                child: _photo != null
                    ? ClipOval(child: Image.memory(base64Decode(_photo!), width: 90, height: 90, fit: BoxFit.cover))
                    : (_editing && !_removePhoto && widget.staff!.hasPhoto
                        ? StaffAvatar(widget.staff!, size: 90)
                        : CircleAvatar(radius: 45, backgroundColor: pal.goldSoft, child: Icon(Icons.add_a_photo_outlined, color: pal.gold))),
              ),
            ),
            if (_editing && (_photo != null || widget.staff!.hasPhoto) && !_removePhoto)
              Center(
                child: TextButton(
                  onPressed: () => setState(() {
                    _photo = null;
                    _removePhoto = true;
                  }),
                  child: Text(Loc.t('Remove photo', 'تصویر ہٹائیں'), style: TextStyle(color: pal.red)),
                ),
              ),
            const SizedBox(height: 12),
            _f(_name, Loc.t('Name *', 'نام *'), Icons.person_outline),
            _f(_father, Loc.t('Father / husband name', 'والد / شوہر کا نام'), Icons.person_outline),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<String>(
                initialValue: _designation,
                isExpanded: true,
                dropdownColor: pal.card,
                decoration: ThemeManager.field(Loc.t('Designation', 'عہدہ'), icon: Icons.work_outline),
                items: [for (final d in StaffRepo.designations) DropdownMenuItem(value: d, child: Text(d))],
                onChanged: (v) => setState(() => _designation = v ?? 'Teacher'),
              ),
            ),
            Row(children: [
              Expanded(child: _f(_code, Loc.t('Staff ID', 'اسٹاف آئی ڈی'), Icons.badge_outlined, type: TextInputType.text)),
              const SizedBox(width: 10),
              Expanded(child: _f(_subject, Loc.t('Subject(s)', 'مضمون'), Icons.menu_book_outlined)),
            ]),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<String?>(
                key: ValueKey('ct-${_classes.length}'),
                initialValue: _classes.any((c) => c.id == _classId) ? _classId : null,
                isExpanded: true,
                dropdownColor: pal.card,
                decoration: ThemeManager.field(Loc.t('Class teacher of', 'کلاس ٹیچر'), icon: Icons.class_outlined),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(Loc.t('None', 'کوئی نہیں'))),
                  for (final c in _classes) DropdownMenuItem<String?>(value: c.id, child: Text(c.label)),
                ],
                onChanged: (v) => setState(() => _classId = v),
              ),
            ),
            _f(_phone, Loc.t('Phone (WhatsApp)', 'فون (واٹس ایپ)'), Icons.phone_outlined,
                type: TextInputType.phone, suffix: ContactPickButton(phone: _phone, name: _name)),
            _f(_cnic, Loc.t('CNIC', 'شناختی کارڈ'), Icons.credit_card, type: TextInputType.number),
            _f(_qual, Loc.t('Qualification', 'تعلیم'), Icons.school_outlined),
            if (Perm.canSalary) _f(_salary, Loc.t('Monthly salary', 'ماہانہ تنخواہ'), Icons.payments_outlined, type: TextInputType.number, prefix: '${Fmt.currency} '),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DateField(label: Loc.t('Joining date', 'تاریخ شمولیت'), value: _join, onChanged: (d) => setState(() => _join = d)),
            ),
            _f(_address, Loc.t('Address', 'پتہ'), Icons.place_outlined, lines: 2),
            _f(_notes, Loc.t('Notes', 'نوٹس'), Icons.notes, lines: 2),
            const SizedBox(height: 8),
            GoldButton(label: Loc.t('Save', 'محفوظ کریں'), icon: Icons.check_circle, busy: _busy, onPressed: _save),
          ]),
        ),
      ),
    );
  }
}

// =====================================================================================================
// Staff profile: tankhwah, peshgi, haazri, timetable
// =====================================================================================================

class StaffProfileScreen extends StatefulWidget {
  final String staffId;
  const StaffProfileScreen({super.key, required this.staffId});

  @override
  State<StaffProfileScreen> createState() => _StaffProfileScreenState();
}

class _StaffProfileScreenState extends State<StaffProfileScreen> with AutoRefresh {
  Staff? _s;
  List<SalaryEntry> _pays = [];
  double _advance = 0;
  AttSummary _att = const AttSummary();
  List<(TimetableSlot, String)> _periods = [];
  String _className = '';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final s = await StaffRepo.get(widget.staffId);
    final pays = s == null || !Perm.canSalary ? <SalaryEntry>[] : await SalaryRepo.forStaff(s.id);
    final adv = s == null || !Perm.canSalary ? 0.0 : await SalaryRepo.advanceBalance(s.id);
    final att = s == null ? const AttSummary() : await StaffRepo.monthSummary(s.id, ymOf(Fmt.today()));
    final tt = s == null ? <(TimetableSlot, String)>[] : await TimetableRepo.forTeacher(s.id);
    final cls = s?.classId == null ? null : await ClassRepo.get(s!.classId!);
    if (!mounted) return;
    setState(() {
      _s = s;
      _pays = pays;
      _advance = adv;
      _att = att;
      _periods = tt;
      _className = cls?.label ?? '';
      _loaded = true;
    });
  }

  Future<void> _menu(String v) async {
    final s = _s;
    if (s == null) return;
    switch (v) {
      case 'edit':
        await push(context, StaffFormScreen(staff: s));
        break;
      case 'left':
        if (await confirm(context, Loc.t('Mark as left?', 'چھوڑ گیا؟'), s.name)) await StaffRepo.setStatus(s.id, 'left');
        break;
      case 'active':
        await StaffRepo.setStatus(s.id, 'active');
        break;
      case 'delete':
        if (!await confirm(context, Loc.t('Delete staff?', 'اسٹاف مٹائیں؟'), s.name, danger: true, yes: Loc.t('Delete', 'مٹائیں'))) return;
        try {
          await StaffRepo.delete(s.id);
          if (mounted) Navigator.pop(context);
        } catch (e) {
          if (mounted) toast(context, _err(e));
        }
        break;
    }
  }

  Future<void> _slip(SalaryEntry e) async {
    final s = _s;
    if (s == null) return;
    final att = e.isAdvance ? null : await StaffRepo.monthSummary(s.id, e.month);
    final b = await PdfMore.salarySlip(s, e, att: att);
    if (!mounted) return;
    await showGymSheet<void>(
      context,
      title: e.isAdvance ? Loc.t('Advance', 'پیشگی') : Loc.t('Salary · ${Challan.monthLabel(e.month)}', 'تنخواہ · ${Challan.monthLabel(e.month)}'),
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(Fmt.money(e.net), textAlign: TextAlign.center, style: TextStyle(color: pal.gold, fontSize: 28, fontWeight: FontWeight.w900)),
        Text('${Fmt.date(e.paidOn)} · ${e.method}', textAlign: TextAlign.center, style: TextStyle(color: pal.muted)),
        const SizedBox(height: 14),
        GoldButton(label: Loc.t('Print slip', 'سلپ پرنٹ'), icon: Icons.print_outlined, onPressed: () => PdfService.printPdf(b, 'Salary slip ${s.name}')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => PdfService.sharePdf(b, 'Salary-${s.name}-${e.month}.pdf'),
          icon: Icon(Icons.share_outlined, color: pal.gold),
          label: Text(Loc.t('Share PDF', 'پی ڈی ایف بھیجیں'), style: TextStyle(color: pal.ink)),
        ),
        if (Perm.isOwner || e.paidOn == Fmt.todayYmd())
          TextButton.icon(
            onPressed: () async {
              if (!await confirm(ctx, Loc.t('Delete this entry?', 'یہ اندراج مٹائیں؟'), Loc.t('Its expense entry will also be removed.', 'اس کا خرچ بھی ہٹ جائے گا۔'),
                  danger: true, yes: Loc.t('Delete', 'مٹائیں'))) {
                return;
              }
              try {
                await SalaryRepo.delete(e);
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (x) {
                if (ctx.mounted) toast(ctx, _err(x));
              }
            },
            icon: Icon(Icons.delete_outline, color: pal.red),
            label: Text(Loc.t('Delete', 'مٹائیں'), style: TextStyle(color: pal.red)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (!_loaded) return Scaffold(backgroundColor: pal.bg, appBar: gymAppBar(''), body: Center(child: CircularProgressIndicator(color: pal.gold)));
    if (s == null) {
      return Scaffold(backgroundColor: pal.bg, appBar: gymAppBar(''), body: EmptyState(icon: Icons.person_off_outlined, title: Loc.t('Not found', 'نہیں ملا')));
    }
    final paidThisMonth = _pays.any((p) => !p.isAdvance && p.month == ymOf(Fmt.today()));
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(s.name, subtitle: '${s.designation} · ${s.code}', actions: [
        if (Perm.canStaff)
          PopupMenuButton<String>(
            color: pal.card,
            onSelected: _menu,
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'تبدیل کریں'))),
              if (s.isActive) PopupMenuItem(value: 'left', child: Text(Loc.t('Mark as left', 'چھوڑ گیا'))),
              if (!s.isActive) PopupMenuItem(value: 'active', child: Text(Loc.t('Make active', 'دوبارہ فعال'))),
              if (Perm.isOwner) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'مٹائیں'), style: TextStyle(color: pal.red))),
            ],
          ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        HeroHeader(
          child: Row(children: [
            StaffAvatar(s, size: 62),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.name, style: TextStyle(color: pal.onHeader, fontSize: 19, fontWeight: FontWeight.w900)),
                Text([s.designation, if (s.subject.isNotEmpty) s.subject].join(' · '), style: TextStyle(color: pal.gold, fontWeight: FontWeight.w700)),
                if (_className.isNotEmpty)
                  Text(Loc.t('Class teacher: $_className', 'کلاس ٹیچر: $_className'), style: TextStyle(color: pal.onHeader.withValues(alpha: 0.7))),
                if (Perm.canSalary)
                  Text(Loc.t('Salary ${Fmt.money(s.salary)}${_advance > 0.5 ? ' · advance ${Fmt.money(_advance)}' : ''}',
                          'تنخواہ ${Fmt.money(s.salary)}${_advance > 0.5 ? ' · پیشگی ${Fmt.money(_advance)}' : ''}'),
                      style: TextStyle(color: pal.onHeader.withValues(alpha: 0.7))),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (s.phone.isNotEmpty) ActionChip(avatar: Icon(Icons.call_outlined, size: 18, color: pal.gold), label: Text(Loc.t('Call', 'کال')), onPressed: () => Messaging.call(context, s.phone)),
          if (s.phone.isNotEmpty)
            ActionChip(
                avatar: Icon(Icons.chat_outlined, size: 18, color: pal.gold),
                label: const Text('WhatsApp'),
                onPressed: () => Messaging.whatsApp(context, s.phone, 'Assalam o Alaikum ${s.name},\n')),
          if (Perm.canSalary && s.isActive)
            ActionChip(
              avatar: Icon(Icons.payments_outlined, size: 18, color: pal.green),
              label: Text(paidThisMonth ? Loc.t('Pay salary (again)', 'تنخواہ (دوبارہ)') : Loc.t('Pay salary', 'تنخواہ دیں')),
              onPressed: () => showPaySalarySheet(context, s),
            ),
          if (Perm.canSalary && s.isActive)
            ActionChip(
              avatar: Icon(Icons.savings_outlined, size: 18, color: pal.amber),
              label: Text(Loc.t('Give advance', 'پیشگی دیں')),
              onPressed: () => showAdvanceSheet(context, s),
            ),
        ]),
        SectionTitle(Loc.t('Attendance this month', 'اس مہینے کی حاضری')),
        PCard(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('P ${_att.present}', color: pal.green, soft: pal.greenSoft),
            Pill('A ${_att.absent}', color: pal.red, soft: pal.redSoft),
            Pill('L ${_att.late}', color: pal.amber, soft: pal.amberSoft),
            Pill('Lv ${_att.leave}', color: pal.blue, soft: pal.blueSoft),
          ]),
        ),
        if (_periods.isNotEmpty) ...[
          SectionTitle(Loc.t('Weekly periods (${_periods.length})', 'ہفتہ وار پیریڈ (${_periods.length})')),
          PCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var d = 1; d <= 6; d++)
                if (_periods.any((p) => p.$1.day == d))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      '${TimetableSlot.dayNames[d]}:  ${_periods.where((p) => p.$1.day == d).map((p) => 'P${p.$1.period} ${p.$1.subject} (${p.$2})').join(' · ')}',
                      style: TextStyle(color: pal.ink, fontSize: 13),
                    ),
                  ),
            ]),
          ),
        ],
        if (Perm.canSalary) ...[
          SectionTitle(Loc.t('Salary record', 'تنخواہ کا ریکارڈ')),
          if (_pays.isEmpty)
            PCard(child: Text(Loc.t('No salary paid yet', 'ابھی کوئی تنخواہ نہیں دی'), style: TextStyle(color: pal.muted)))
          else
            PCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final p in _pays)
                  ListTile(
                    dense: true,
                    onTap: () => _slip(p),
                    leading: Icon(p.isAdvance ? Icons.savings_outlined : Icons.payments_outlined, color: p.isAdvance ? pal.amber : pal.green),
                    title: Text(p.isAdvance ? Loc.t('Advance', 'پیشگی') : Challan.monthLabel(p.month), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${Fmt.date(p.paidOn)} · ${p.method}${p.advanceCut > 0 ? ' · advance cut ${Fmt.number(p.advanceCut)}' : ''}${p.deduction > 0 ? ' · deduction ${Fmt.number(p.deduction)}' : ''}',
                        style: TextStyle(color: pal.muted, fontSize: 12)),
                    trailing: Text(Fmt.money(p.net), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                  ),
              ]),
            ),
        ],
        SectionTitle(Loc.t('Details', 'تفصیل')),
        PCard(
          child: Column(children: [
            InfoRow(Loc.t('Father / husband', 'والد / شوہر'), s.fatherName, icon: Icons.person_outline),
            InfoRow(Loc.t('Phone', 'فون'), s.phone, icon: Icons.phone_outlined),
            InfoRow(Loc.t('CNIC', 'شناختی کارڈ'), s.cnic, icon: Icons.credit_card),
            InfoRow(Loc.t('Qualification', 'تعلیم'), s.qualification, icon: Icons.school_outlined),
            InfoRow(Loc.t('Joined', 'شمولیت'), Fmt.date(s.joinDate), icon: Icons.event),
            InfoRow(Loc.t('Address', 'پتہ'), s.address, icon: Icons.place_outlined),
            if (s.notes.isNotEmpty) InfoRow(Loc.t('Notes', 'نوٹس'), s.notes, icon: Icons.notes),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================================================
// Tankhwah / peshgi sheets
// =====================================================================================================

Future<void> showPaySalarySheet(BuildContext context, Staff s, {String? ym}) async {
  var month = Fmt.parseYmd('${ym ?? ymOf(Fmt.today())}-01') ?? Fmt.today();
  final adv = await SalaryRepo.advanceBalance(s.id);
  final att = await StaffRepo.monthSummary(s.id, ymOf(month));
  if (!context.mounted) return;
  final basic = TextEditingController(text: s.salary.toStringAsFixed(0));
  final allowance = TextEditingController();
  final deduction = TextEditingController();
  final cut = TextEditingController();
  final note = TextEditingController();
  var method = 'Cash';
  var busy = false;
  String? error;
  final done = await showGymSheet<SalaryEntry>(
    context,
    title: Loc.t('Pay salary · ${s.name}', 'تنخواہ · ${s.name}'),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final net = Fmt.toDouble(basic.text) + Fmt.toDouble(allowance.text) - Fmt.toDouble(deduction.text) - Fmt.toDouble(cut.text);
      Widget money(TextEditingController c, String label, IconData icon) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              onChanged: (_) => setS(() {}),
              decoration: ThemeManager.field(label, icon: icon, prefixText: '${Fmt.currency} '),
            ),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PCard(
          color: pal.cardAlt,
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            IconButton(onPressed: () => setS(() => month = Fmt.addMonths(month, -1)), icon: Icon(Icons.chevron_left, color: pal.gold)),
            Expanded(child: Text(Fmt.monthLabel(month), textAlign: TextAlign.center, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w900))),
            IconButton(onPressed: () => setS(() => month = Fmt.addMonths(month, 1)), icon: Icon(Icons.chevron_right, color: pal.gold)),
          ]),
        ),
        if (att.days > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(Loc.t('This month: present ${att.attended}, absent ${att.absent}, leave ${att.leave}', 'اس مہینے: حاضر ${att.attended}، غیر حاضر ${att.absent}، چھٹی ${att.leave}'),
                style: TextStyle(color: pal.muted, fontSize: 12.5)),
          ),
        const SizedBox(height: 10),
        money(basic, Loc.t('Basic salary', 'بنیادی تنخواہ'), Icons.payments_outlined),
        money(allowance, Loc.t('Allowance / bonus', 'الاؤنس / بونس'), Icons.add_circle_outline),
        money(deduction, Loc.t('Deduction (absents…)', 'کٹوتی (غیر حاضری…)'), Icons.remove_circle_outline),
        if (adv > 0.5) money(cut, Loc.t('Advance cut (balance ${Fmt.number(adv)})', 'پیشگی کٹوتی (باقی ${Fmt.number(adv)})'), Icons.savings_outlined),
        ChoiceChips<String>(options: [for (final m in paymentMethods) (m, m)], value: method, onChanged: (v) => setS(() => method = v)),
        const SizedBox(height: 10),
        TextField(controller: note, decoration: ThemeManager.field(Loc.t('Note', 'نوٹ'), icon: Icons.notes)),
        const SizedBox(height: 12),
        Text(Loc.t('Net: ${Fmt.money(net)}', 'خالص: ${Fmt.money(net)}'),
            textAlign: TextAlign.center, style: TextStyle(color: net < 0 ? pal.red : pal.gold, fontSize: 20, fontWeight: FontWeight.w900)),
        if (error != null) Text(error!, textAlign: TextAlign.center, style: TextStyle(color: pal.red)),
        const SizedBox(height: 12),
        GoldButton(
          label: Loc.t('Pay', 'ادا کریں'),
          icon: Icons.check_circle,
          busy: busy,
          onPressed: () async {
            final ymSel = ymOf(month);
            if (await SalaryRepo.paidFor(s.id, ymSel)) {
              if (!ctx.mounted) return;
              final ok = await confirm(ctx, Loc.t('Already paid?', 'پہلے ہی ادا؟'),
                  Loc.t('Salary for ${Fmt.monthLabel(month)} is already paid. Pay again?', '${Fmt.monthLabel(month)} کی تنخواہ پہلے ہی ادا ہو چکی۔ دوبارہ؟'));
              if (!ok) return;
            }
            setS(() => busy = true);
            try {
              final e = await SalaryRepo.pay(
                staff: s,
                ym: ymSel,
                basic: Fmt.toDouble(basic.text),
                allowance: Fmt.toDouble(allowance.text),
                deduction: Fmt.toDouble(deduction.text),
                advanceCut: Fmt.toDouble(cut.text),
                method: method,
                note: note.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx, e);
            } catch (e) {
              setS(() {
                busy = false;
                error = _err(e);
              });
            }
          },
        ),
      ]);
    }),
  );
  if (done != null && context.mounted) {
    final b = await PdfMore.salarySlip(s, done, att: await StaffRepo.monthSummary(s.id, done.month));
    if (!context.mounted) return;
    if (await confirm(context, Loc.t('Salary paid ✓', 'تنخواہ ادا ✓'), Loc.t('Print the salary slip?', 'تنخواہ سلپ پرنٹ کریں؟'), yes: Loc.t('Print', 'پرنٹ'))) {
      await PdfService.printPdf(b, 'Salary slip ${s.name}');
    }
  }
}

Future<void> showAdvanceSheet(BuildContext context, Staff s) async {
  final amount = TextEditingController();
  final note = TextEditingController();
  var method = 'Cash';
  String? error;
  var busy = false;
  await showGymSheet<void>(
    context,
    title: Loc.t('Advance · ${s.name}', 'پیشگی · ${s.name}'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: ThemeManager.field(Loc.t('Amount', 'رقم'), icon: Icons.savings_outlined, prefixText: '${Fmt.currency} '),
        ),
        const SizedBox(height: 10),
        ChoiceChips<String>(options: [for (final m in paymentMethods) (m, m)], value: method, onChanged: (v) => setS(() => method = v)),
        const SizedBox(height: 10),
        TextField(controller: note, decoration: ThemeManager.field(Loc.t('Note', 'نوٹ'), icon: Icons.notes)),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(Loc.t('Recover it later from salary ("Advance cut").', 'بعد میں تنخواہ سے کاٹیں ("پیشگی کٹوتی")۔'), style: TextStyle(color: pal.muted, fontSize: 12)),
        ),
        if (error != null) Text(error!, style: TextStyle(color: pal.red)),
        const SizedBox(height: 12),
        GoldButton(
          label: Loc.t('Give advance', 'پیشگی دیں'),
          busy: busy,
          onPressed: () async {
            setS(() => busy = true);
            try {
              await SalaryRepo.advance(staff: s, amount: Fmt.toDouble(amount.text), method: method, note: note.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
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
}

// =====================================================================================================
// Staff haazri
// =====================================================================================================

class StaffAttendanceScreen extends StatefulWidget {
  const StaffAttendanceScreen({super.key});

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  DateTime _date = Fmt.today();
  List<Staff> _staff = [];
  Map<String, String> _marks = {};
  Map<String, String> _saved = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await StaffRepo.all();
    final saved = await StaffRepo.attendanceDay(Fmt.ymd(_date));
    if (!mounted) return;
    setState(() {
      _staff = s;
      _saved = saved;
      _marks = {for (final x in s) x.id: saved[x.id] ?? Att.present};
    });
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _marks.entries.any((e) => _saved[e.key] != e.value);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Staff attendance', 'اسٹاف حاضری')),
      bottomNavigationBar: !Perm.canStaff || _staff.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: GoldButton(
                  label: _saved.isNotEmpty && !dirty ? Loc.t('Saved ✓', 'محفوظ ✓') : Loc.t('Save', 'محفوظ کریں'),
                  busy: _busy,
                  onPressed: _saved.isNotEmpty && !dirty
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await StaffRepo.saveAttendance(Fmt.ymd(_date), _marks);
                            if (mounted) {
                              setState(() {
                                _saved = Map.of(_marks);
                                _busy = false;
                              });
                            }
                          } catch (e) {
                            if (mounted) {
                              setState(() => _busy = false);
                              toast(context, _err(e));
                            }
                          }
                        },
                ),
              ),
            ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        DateField(
          label: Loc.t('Date', 'تاریخ'),
          value: _date,
          last: Fmt.today(),
          onChanged: (d) {
            _date = d;
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (_staff.isEmpty) EmptyState(icon: Icons.badge_outlined, title: Loc.t('No staff yet', 'ابھی کوئی اسٹاف نہیں')),
        for (final s in _staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PCard(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Row(children: [
                StaffAvatar(s, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                    Text(s.designation, style: TextStyle(color: pal.muted, fontSize: 11.5)),
                  ]),
                ),
                for (final v in Att.all)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: Perm.canStaff ? () => setState(() => _marks[s.id] = v) : null,
                      child: Container(
                        width: 36,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _marks[s.id] == v ? attColor(v) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _marks[s.id] == v ? attColor(v) : pal.border),
                        ),
                        child: Text(Att.short(v),
                            style: TextStyle(color: _marks[s.id] == v ? Colors.white : pal.muted, fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }
}

// =====================================================================================================
// Mahine ki tankhwah sheet
// =====================================================================================================

class SalarySheetScreen extends StatefulWidget {
  const SalarySheetScreen({super.key});

  @override
  State<SalarySheetScreen> createState() => _SalarySheetScreenState();
}

class _SalarySheetScreenState extends State<SalarySheetScreen> with AutoRefresh {
  DateTime _month = DateTime.utc(Fmt.today().year, Fmt.today().month, 1);
  List<Staff> _staff = [];
  Map<String, double> _paid = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final s = await StaffRepo.all();
    final p = await SalaryRepo.ofMonth(ymOf(_month));
    final m = <String, double>{};
    for (final e in p) {
      m[e.staffId] = (m[e.staffId] ?? 0) + e.net;
    }
    if (mounted) {
      setState(() {
        _staff = s;
        _paid = m;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _staff.fold<double>(0, (a, s) => a + s.salary);
    final paid = _paid.values.fold<double>(0, (a, v) => a + v);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Salary sheet', 'تنخواہ شیٹ'), subtitle: Loc.t('Paid ${Fmt.money(paid)} of ${Fmt.money(total)}', '${Fmt.money(total)} میں سے ${Fmt.money(paid)} ادا')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        PCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(children: [
            IconButton(
                onPressed: () {
                  _month = Fmt.addMonths(_month, -1);
                  _load();
                },
                icon: Icon(Icons.chevron_left, color: pal.gold)),
            Expanded(child: Text(Fmt.monthLabel(_month), textAlign: TextAlign.center, style: TextStyle(color: pal.ink, fontSize: 17, fontWeight: FontWeight.w900))),
            IconButton(
                onPressed: () {
                  _month = Fmt.addMonths(_month, 1);
                  _load();
                },
                icon: Icon(Icons.chevron_right, color: pal.gold)),
          ]),
        ),
        const SizedBox(height: 10),
        for (final s in _staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PCard(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: StaffAvatar(s),
                title: Text(s.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                subtitle: Text('${s.designation} · ${Fmt.money(s.salary)}', style: TextStyle(color: pal.muted, fontSize: 12)),
                trailing: _paid.containsKey(s.id)
                    ? Pill(Fmt.money(_paid[s.id]!), color: pal.green, soft: pal.greenSoft, icon: Icons.check)
                    : FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: pal.gold, foregroundColor: pal.onGold),
                        onPressed: () => showPaySalarySheet(context, s, ym: ymOf(_month)),
                        child: Text(Loc.t('Pay', 'ادا')),
                      ),
                onTap: () => push(context, StaffProfileScreen(staffId: s.id)),
              ),
            ),
          ),
      ]),
    );
  }
}
