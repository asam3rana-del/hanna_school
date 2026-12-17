import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../services/messaging.dart';
import '../services/pdf_more.dart';
import '../services/pdf_service.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';

String _err(Object e) => e is ArgumentError ? '${e.message}' : '$e';

// =====================================================================================================
// Timetable
// =====================================================================================================

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> with AutoRefresh {
  List<SchoolClass> _classes = [];
  String? _classId;
  List<TimetableSlot> _slots = [];
  List<Staff> _teachers = [];
  int _periods = 8;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final c = await ClassRepo.all(activeOnly: true);
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final s = cid == null ? <TimetableSlot>[] : await TimetableRepo.forClass(cid);
    final t = await StaffRepo.all();
    if (!mounted) return;
    setState(() {
      _periods = (prefs.getInt('tt_periods') ?? 8).clamp(4, 10).toInt();
      _classes = c;
      _classId = cid;
      _slots = s;
      _teachers = t;
    });
  }

  TimetableSlot? _at(int d, int p) => _slots.where((s) => s.day == d && s.period == p).firstOrNull;

  Future<void> _edit(int day, int period) async {
    final cid = _classId;
    if (cid == null || !Perm.canTimetable) return;
    final cur = _at(day, period);
    final sameP = _slots.where((s) => s.period == period && s.startTime.isNotEmpty).firstOrNull;
    final subject = TextEditingController(text: cur?.subject ?? '');
    final start = TextEditingController(text: cur?.startTime ?? sameP?.startTime ?? '');
    final end = TextEditingController(text: cur?.endTime ?? sameP?.endTime ?? '');
    String? teacher = cur?.teacherId;
    var allDays = false;
    String? error;
    final subjects = (await SubjectRepo.forClass(cid)).map((e) => e.name).toList();
    if (!mounted) return;
    await showGymSheet<void>(
      context,
      title: '${TimetableSlot.dayNames[day]} · ${Loc.t('Period', 'پیریڈ')} $period',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (subjects.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in [...subjects, 'Break', 'Assembly', 'Games', 'Library'])
                ActionChip(label: Text(n), onPressed: () => setS(() => subject.text = n)),
            ]),
          const SizedBox(height: 10),
          TextField(controller: subject, decoration: ThemeManager.field(Loc.t('Subject (empty = free)', 'مضمون (خالی = فارغ)'), icon: Icons.menu_book_outlined)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            initialValue: _teachers.any((t) => t.id == teacher) ? teacher : null,
            isExpanded: true,
            dropdownColor: pal.card,
            decoration: ThemeManager.field(Loc.t('Teacher', 'ٹیچر'), icon: Icons.person_outline),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(Loc.t('None', 'کوئی نہیں'))),
              for (final t in _teachers) DropdownMenuItem<String?>(value: t.id, child: Text(t.name)),
            ],
            onChanged: (v) => setS(() => teacher = v),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: start, decoration: ThemeManager.field(Loc.t('Start (8:00)', 'شروع'), icon: Icons.schedule))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: end, decoration: ThemeManager.field(Loc.t('End (8:40)', 'ختم')))),
          ]),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: allDays,
            onChanged: (v) => setS(() => allDays = v ?? false),
            title: Text(Loc.t('Same for all days (Mon–Sat)', 'سب دن ایک جیسا (پیر تا ہفتہ)'), style: TextStyle(color: pal.ink)),
          ),
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 10),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              try {
                await TimetableRepo.setSlot(
                    classId: cid,
                    day: day,
                    period: period,
                    subject: subject.text,
                    teacherId: teacher,
                    startTime: start.text,
                    endTime: end.text,
                    allDays: allDays);
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                setS(() => error = _err(e));
              }
            },
          ),
        ]),
      ),
    );
    _load();
  }

  Future<void> _setPeriods() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final v = await showGymSheet<int>(
      context,
      title: Loc.t('Periods per day', 'روزانہ پیریڈ'),
      builder: (ctx) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 4; i <= 10; i++) ChoiceChip(label: Text('$i'), selected: i == _periods, onSelected: (_) => Navigator.pop(ctx, i)),
      ]),
    );
    if (v == null) return;
    await prefs.setInt('tt_periods', v);
    setState(() => _periods = v);
  }

  Future<void> _pdf() async {
    final cls = _classes.where((c) => c.id == _classId).firstOrNull;
    if (cls == null) return;
    try {
      final b = await PdfMore.timetable(cls.label, _slots, _periods);
      await PdfService.printPdf(b, 'Timetable ${cls.label}');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = Fmt.today().weekday; // 1 Mon .. 7 Sun
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Timetable', 'ٹائم ٹیبل'), actions: [
        if (Perm.canTimetable) IconButton(tooltip: Loc.t('Periods', 'پیریڈ'), onPressed: _setPeriods, icon: Icon(Icons.view_week_outlined, color: pal.gold)),
        IconButton(onPressed: _slots.isEmpty ? null : _pdf, icon: Icon(Icons.print_outlined, color: pal.gold)),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        ChoiceChips<String>(
          options: [for (final c in _classes) (c.id, c.label)],
          value: _classId ?? '',
          onChanged: (v) {
            _classId = v;
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (Perm.canTimetable)
          Text(Loc.t('Tap a box to set subject and teacher.', 'مضمون اور ٹیچر کے لیے خانہ دبائیں۔'), style: TextStyle(color: pal.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const FixedColumnWidth(96),
            columnWidths: const {0: FixedColumnWidth(52)},
            border: TableBorder.all(color: pal.border, borderRadius: BorderRadius.circular(10)),
            children: [
              TableRow(decoration: BoxDecoration(color: pal.cardAlt), children: [
                const SizedBox(height: 40),
                for (var p = 1; p <= _periods; p++)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(children: [
                      Text('P$p', style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                      Text(_slots.where((s) => s.period == p && s.startTime.isNotEmpty).firstOrNull?.startTime ?? '',
                          style: TextStyle(color: pal.muted, fontSize: 10.5)),
                    ]),
                  ),
              ]),
              for (var d = 1; d <= 6; d++)
                TableRow(decoration: BoxDecoration(color: d == today ? pal.goldSoft : pal.card), children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
                    child: Text(TimetableSlot.dayNames[d], style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                  ),
                  for (var p = 1; p <= _periods; p++)
                    InkWell(
                      onTap: () => _edit(d, p),
                      child: SizedBox(
                        height: 58,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: _at(d, p) == null
                              ? Center(child: Icon(Icons.add, size: 16, color: pal.border))
                              : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  Text(_at(d, p)!.subject,
                                      maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                                      style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700, fontSize: 12.5)),
                                  if (_at(d, p)!.teacherName.isNotEmpty)
                                    Text(_at(d, p)!.teacherName,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                                        style: TextStyle(color: pal.muted, fontSize: 10.5)),
                                ]),
                        ),
                      ),
                    ),
                ]),
            ],
          ),
        ),
      ]),
    );
  }
}

// =====================================================================================================
// Homework / diary
// =====================================================================================================

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({super.key});

  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> with AutoRefresh {
  DateTime _date = Fmt.today();
  List<SchoolClass> _classes = [];
  String? _classId; // null = sab
  List<Homework> _list = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final c = await ClassRepo.all(activeOnly: true);
    final l = await HomeworkRepo.forDate(Fmt.ymd(_date), classId: _classId);
    if (!mounted) return;
    setState(() {
      _classes = c;
      _list = l;
    });
  }

  Future<void> _edit([Homework? h]) async {
    var classId = h?.classId ?? _classId ?? (_classes.isEmpty ? null : _classes.first.id);
    if (classId == null) return;
    final subject = TextEditingController(text: h?.subject ?? '');
    final body = TextEditingController(text: h?.body ?? '');
    var subjects = (await SubjectRepo.forClass(classId!)).map((e) => e.name).toList();
    String? error;
    if (!mounted) return;
    await showGymSheet<void>(
      context,
      title: h == null ? Loc.t('Add homework', 'ہوم ورک شامل') : Loc.t('Edit homework', 'ہوم ورک میں تبدیلی'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (h == null)
            ChoiceChips<String>(
              options: [for (final c in _classes) (c.id, c.label)],
              value: classId!,
              onChanged: (v) async {
                final s = (await SubjectRepo.forClass(v)).map((e) => e.name).toList();
                setS(() {
                  classId = v;
                  subjects = s;
                });
              },
            ),
          const SizedBox(height: 10),
          if (subjects.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in subjects) ActionChip(label: Text(n), onPressed: () => setS(() => subject.text = n)),
            ]),
          const SizedBox(height: 10),
          TextField(controller: subject, decoration: ThemeManager.field(Loc.t('Subject', 'مضمون'), icon: Icons.menu_book_outlined)),
          const SizedBox(height: 10),
          TextField(controller: body, maxLines: 4, decoration: ThemeManager.field(Loc.t('Homework', 'ہوم ورک'), icon: Icons.edit_note)),
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              try {
                if (h == null) {
                  await HomeworkRepo.add(classId: classId!, date: Fmt.ymd(_date), subject: subject.text, body: body.text);
                } else {
                  await HomeworkRepo.update(h, subject: subject.text, body: body.text);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                setS(() => error = _err(e));
              }
            },
          ),
          if (h != null && Perm.canManage)
            TextButton.icon(
              onPressed: () async {
                await HomeworkRepo.delete(h.id);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: Icon(Icons.delete_outline, color: pal.red),
              label: Text(Loc.t('Delete', 'مٹائیں'), style: TextStyle(color: pal.red)),
            ),
        ]),
      ),
    );
    _load();
  }

  Future<void> _share(String classId) async {
    final items = _list.where((h) => h.classId == classId).toList();
    if (items.isEmpty) return;
    final text = Messaging.homeworkText(items.first.className, Fmt.ymd(_date), [for (final h in items) (h.subject, h.body)]);
    await Messaging.share(context, text, subject: 'Homework ${items.first.className}');
  }

  @override
  Widget build(BuildContext context) {
    final byClass = <String, List<Homework>>{};
    for (final h in _list) {
      (byClass[h.classId] ??= []).add(h);
    }
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Homework / diary', 'ہوم ورک / ڈائری')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: pal.gold,
        foregroundColor: pal.onGold,
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(Loc.t('Homework', 'ہوم ورک')),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        DateField(
          label: Loc.t('Date', 'تاریخ'),
          value: _date,
          onChanged: (d) {
            _date = d;
            _load();
          },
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
        const SizedBox(height: 10),
        if (_list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: EmptyState(icon: Icons.edit_note, title: Loc.t('No homework for this day', 'اس دن کا کوئی ہوم ورک نہیں')),
          ),
        for (final e in byClass.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(e.value.first.className, style: TextStyle(color: pal.gold, fontWeight: FontWeight.w900))),
                  TextButton.icon(
                    onPressed: () => _share(e.key),
                    icon: Icon(Icons.share_outlined, size: 18, color: pal.gold),
                    label: Text(Loc.t('Send to parents', 'والدین کو بھیجیں'), style: TextStyle(color: pal.ink, fontSize: 12.5)),
                  ),
                ]),
                for (final h in e.value)
                  InkWell(
                    onTap: () => _edit(h),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: 92,
                          child: Text(h.subject.isEmpty ? '-' : h.subject, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                        ),
                        Expanded(child: Text(h.body, style: TextStyle(color: pal.ink))),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }
}
