import 'package:flutter/material.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../services/messaging.dart';
import '../services/pdf_more.dart';
import '../services/pdf_service.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';
import 'student_profile_screen.dart';

Color attColor(String s) => switch (s) {
      Att.absent => pal.red,
      Att.late => pal.amber,
      Att.leave => pal.blue,
      _ => pal.green,
    };

/// Class ki roz ki haazri.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> with AutoRefresh {
  List<SchoolClass> _classes = [];
  String? _classId;
  DateTime _date = Fmt.today();
  List<StudentSummary> _students = [];
  Map<String, String> _marks = {};
  Map<String, String> _saved = {};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() {
    if (!_dirty) _load();
  }

  bool get _dirty => _marks.entries.any((e) => _saved[e.key] != e.value);

  Future<void> _load() async {
    final c = (await ClassRepo.all(activeOnly: true)).where((x) => x.studentCount > 0).toList();
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final st = cid == null ? <StudentSummary>[] : await StudentRepo.summaries(classId: cid);
    final saved = cid == null ? <String, String>{} : await AttendanceRepo.forClassDay(cid, Fmt.ymd(_date));
    if (!mounted) return;
    setState(() {
      _classes = c;
      _classId = cid;
      _students = st;
      _saved = saved;
      _marks = {for (final s in st) s.student.id: saved[s.student.id] ?? Att.present};
      _loading = false;
    });
  }

  Future<void> _save() async {
    final cid = _classId;
    if (cid == null) return;
    setState(() => _busy = true);
    try {
      await AttendanceRepo.save(cid, Fmt.ymd(_date), _marks);
      if (!mounted) return;
      setState(() {
        _saved = Map.of(_marks);
        _busy = false;
      });
      toast(context, Loc.t('Attendance saved', 'حاضری محفوظ'));
      final absent = _students.where((s) => _marks[s.student.id] == Att.absent).toList();
      if (absent.isNotEmpty) await _absentSheet(absent);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e is ArgumentError ? '${e.message}' : '$e');
      }
    }
  }

  Future<void> _absentSheet(List<StudentSummary> absent) async {
    final sent = <String>{};
    final cls = _classes.where((c) => c.id == _classId).firstOrNull?.label ?? '';
    await showGymSheet<void>(
      context,
      title: Loc.t('Absent today (${absent.length})', 'آج غیر حاضر (${absent.length})'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(Loc.t('Tap WhatsApp to inform each parent.', 'ہر والدین کو بتانے کے لیے واٹس ایپ دبائیں۔'), style: TextStyle(color: pal.muted)),
          const SizedBox(height: 8),
          for (final s in absent)
            StudentTile(
              s: s,
              trailing: IconButton(
                icon: Icon(sent.contains(s.student.id) ? Icons.mark_chat_read : Icons.chat_outlined,
                    color: sent.contains(s.student.id) ? pal.green : pal.gold),
                onPressed: () async {
                  final ph = s.student.phone.isNotEmpty ? s.student.phone : s.student.phone2;
                  await Messaging.whatsApp(ctx, ph, Messaging.absentText(s.student.name, cls, Fmt.ymd(_date)));
                  setS(() => sent.add(s.student.id));
                },
              ),
            ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Done', 'ٹھیک ہے'), style: TextStyle(color: pal.muted))),
        ]),
      ),
    );
  }

  Widget _toggle(String sid, String v) {
    final on = _marks[sid] == v;
    final c = attColor(v);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _marks[sid] = v),
        child: Container(
          width: 36,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? c : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? c : pal.border),
          ),
          child: Text(Att.short(v), style: TextStyle(color: on ? Colors.white : pal.muted, fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var sum = const AttSummary();
    for (final v in _marks.values) {
      sum = sum.add(v);
    }
    final marked = _saved.isNotEmpty;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Attendance', 'حاضری'), actions: [
        IconButton(
          tooltip: Loc.t('Monthly report', 'ماہانہ رپورٹ'),
          onPressed: () => push(context, AttendanceReportScreen(classId: _classId)),
          icon: Icon(Icons.calendar_month_outlined, color: pal.gold),
        ),
      ]),
      bottomNavigationBar: _classId == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: GoldButton(
                  label: marked && !_dirty
                      ? Loc.t('Saved ✓', 'محفوظ ✓')
                      : Loc.t('Save attendance (${_students.length})', 'حاضری محفوظ کریں (${_students.length})'),
                  icon: Icons.check_circle,
                  busy: _busy,
                  onPressed: marked && !_dirty ? null : _save,
                ),
              ),
            ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : _classes.isEmpty
              ? EmptyState(icon: Icons.fact_check_outlined, title: Loc.t('No class with students yet', 'ابھی کسی کلاس میں طلبہ نہیں'))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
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
                  ChoiceChips<String>(
                    options: [for (final c in _classes) (c.id, '${c.label} (${c.studentCount})')],
                    value: _classId ?? '',
                    onChanged: (v) {
                      _classId = v;
                      _load();
                    },
                  ),
                  const SizedBox(height: 10),
                  PCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Pill('${Loc.t('P', 'ح')} ${sum.present}', color: pal.green, soft: pal.greenSoft),
                      Pill('${Loc.t('A', 'غ')} ${sum.absent}', color: pal.red, soft: pal.redSoft),
                      Pill('${Loc.t('L', 'د')} ${sum.late}', color: pal.amber, soft: pal.amberSoft),
                      Pill('Lv ${sum.leave}', color: pal.blue, soft: pal.blueSoft),
                      TextButton(
                        onPressed: () => setState(() {
                          for (final k in _marks.keys) {
                            _marks[k] = Att.present;
                          }
                        }),
                        child: Text(Loc.t('All present', 'سب حاضر'), style: TextStyle(color: pal.gold, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                  if (!marked)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(Loc.t('Not marked yet — everyone is Present by default. Tap A for absent.', 'ابھی نہیں لگی — سب پہلے سے حاضر ہیں۔ غیر حاضر کے لیے A دبائیں۔'),
                          style: TextStyle(color: pal.muted, fontSize: 12.5)),
                    ),
                  const SizedBox(height: 8),
                  for (final s in _students)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: PCard(
                        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                        child: Row(children: [
                          SizedBox(
                            width: 30,
                            child: Text(s.student.rollNo.isEmpty ? '-' : s.student.rollNo,
                                style: TextStyle(color: pal.muted, fontWeight: FontWeight.w700)),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: () => push(context, StudentProfileScreen(studentId: s.student.id)),
                              child: Text(s.student.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                            ),
                          ),
                          for (final v in Att.all) _toggle(s.student.id, v),
                        ]),
                      ),
                    ),
                ]),
    );
  }
}

/// Class ka mahana haazri khulasa + register PDF.
class AttendanceReportScreen extends StatefulWidget {
  final String? classId;
  const AttendanceReportScreen({super.key, this.classId});

  @override
  State<AttendanceReportScreen> createState() => _AttendanceReportScreenState();
}

class _AttendanceReportScreenState extends State<AttendanceReportScreen> {
  List<SchoolClass> _classes = [];
  String? _classId;
  DateTime _month = DateTime.utc(Fmt.today().year, Fmt.today().month, 1);
  List<StudentSummary> _students = [];
  Map<String, Map<String, String>> _data = {};
  bool _loading = true;

  String get _ym => ymOf(_month);

  @override
  void initState() {
    super.initState();
    _classId = widget.classId;
    _load();
  }

  Future<void> _load() async {
    final c = (await ClassRepo.all()).where((x) => x.studentCount > 0).toList();
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final st = cid == null ? <StudentSummary>[] : await StudentRepo.summaries(classId: cid);
    final d = cid == null ? <String, Map<String, String>>{} : await AttendanceRepo.classMonth(cid, _ym);
    if (!mounted) return;
    setState(() {
      _classes = c;
      _classId = cid;
      _students = st;
      _data = d;
      _loading = false;
    });
  }

  AttSummary _sum(String sid) {
    var s = const AttSummary();
    for (final v in (_data[sid] ?? const <String, String>{}).values) {
      s = s.add(v);
    }
    return s;
  }

  Future<void> _pdf() async {
    final cls = _classes.where((c) => c.id == _classId).firstOrNull;
    if (cls == null) return;
    try {
      final b = await PdfMore.attendanceRegister(cls, _ym, _students, _data);
      await PdfService.printPdf(b, 'Attendance ${cls.label}');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = _data.values.expand((m) => m.keys).toSet().length;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Attendance report', 'حاضری رپورٹ'),
          subtitle: Loc.t('$days school days marked', '$days دن کی حاضری'),
          actions: [IconButton(onPressed: _students.isEmpty ? null : _pdf, icon: Icon(Icons.print_outlined, color: pal.gold))]),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              PCard(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(children: [
                  IconButton(
                      onPressed: () {
                        _month = Fmt.addMonths(_month, -1);
                        _load();
                      },
                      icon: Icon(Icons.chevron_left, color: pal.gold)),
                  Expanded(
                      child: Text(Fmt.monthLabel(_month),
                          textAlign: TextAlign.center, style: TextStyle(color: pal.ink, fontSize: 17, fontWeight: FontWeight.w900))),
                  IconButton(
                      onPressed: () {
                        _month = Fmt.addMonths(_month, 1);
                        _load();
                      },
                      icon: Icon(Icons.chevron_right, color: pal.gold)),
                ]),
              ),
              const SizedBox(height: 10),
              ChoiceChips<String>(
                options: [for (final c in _classes) (c.id, c.label)],
                value: _classId ?? '',
                onChanged: (v) {
                  _classId = v;
                  _load();
                },
              ),
              const SizedBox(height: 10),
              for (final s in _students)
                () {
                  final a = _sum(s.student.id);
                  final low = a.days > 0 && a.pct < 75;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      onTap: () => push(context, StudentProfileScreen(studentId: s.student.id)),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(s.student.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                            Text(Loc.t('P ${a.present} · A ${a.absent} · L ${a.late} · Lv ${a.leave}', 'ح ${a.present} · غ ${a.absent} · د ${a.late} · چ ${a.leave}'),
                                style: TextStyle(color: pal.muted, fontSize: 12)),
                          ]),
                        ),
                        Text(a.days == 0 ? '-' : '${a.pct.toStringAsFixed(0)}%',
                            style: TextStyle(color: low ? pal.red : pal.green, fontWeight: FontWeight.w900, fontSize: 16)),
                      ]),
                    ),
                  );
                }(),
            ]),
    );
  }
}
