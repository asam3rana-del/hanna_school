import 'package:flutter/material.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../db/user_repository.dart';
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
// Exams list
// =====================================================================================================

class ExamsScreen extends StatefulWidget {
  const ExamsScreen({super.key});

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends State<ExamsScreen> with AutoRefresh {
  List<Exam> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final l = await ExamRepo.all();
    if (mounted) {
      setState(() {
        _list = l;
        _loading = false;
      });
    }
  }

  Future<void> _edit([Exam? e]) async {
    final name = TextEditingController(text: e?.name ?? '');
    final session = TextEditingController(text: e?.session ?? _defaultSession());
    var date = Fmt.parseYmd(e?.startDate) ?? Fmt.today();
    var closed = e?.status == 'closed';
    String? error;
    const presets = ['1st Term', 'Mid Term', '2nd Term', 'Final Term', 'Monthly Test', 'Annual Exam'];
    await showGymSheet<void>(
      context,
      title: e == null ? Loc.t('New exam', 'نیا امتحان') : Loc.t('Edit exam', 'امتحان میں تبدیلی'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in presets) ActionChip(label: Text(p), onPressed: () => setS(() => name.text = p)),
          ]),
          const SizedBox(height: 10),
          TextField(controller: name, decoration: ThemeManager.field(Loc.t('Exam name', 'امتحان کا نام'), icon: Icons.assignment_outlined)),
          const SizedBox(height: 10),
          TextField(controller: session, decoration: ThemeManager.field(Loc.t('Session (e.g. 2026-27)', 'سیشن (مثلاً 2026-27)'), icon: Icons.date_range)),
          const SizedBox(height: 10),
          DateField(label: Loc.t('Start date', 'شروع'), value: date, onChanged: (d) => setS(() => date = d)),
          if (e != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: closed,
              onChanged: (v) => setS(() => closed = v),
              title: Text(Loc.t('Closed (teachers cannot change marks)', 'بند (ٹیچر نمبر نہیں بدل سکتے)'), style: TextStyle(color: pal.ink)),
            ),
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              try {
                await ExamRepo.save(Exam(
                    id: e?.id ?? '', name: name.text, session: session.text, startDate: Fmt.ymd(date), status: closed ? 'closed' : 'open'));
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (x) {
                setS(() => error = _err(x));
              }
            },
          ),
          if (e != null && Perm.isOwner)
            TextButton.icon(
              onPressed: () async {
                if (!await confirm(ctx, Loc.t('Delete exam?', 'امتحان مٹائیں؟'), Loc.t('All marks of this exam will be deleted.', 'اس امتحان کے سب نمبر مٹ جائیں گے۔'),
                    danger: true, yes: Loc.t('Delete', 'مٹائیں'))) {
                  return;
                }
                await ExamRepo.delete(e.id);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: Icon(Icons.delete_outline, color: pal.red),
              label: Text(Loc.t('Delete exam', 'امتحان مٹائیں'), style: TextStyle(color: pal.red)),
            ),
        ]),
      ),
    );
  }

  static String _defaultSession() {
    final t = Fmt.today();
    final y = t.month >= 4 ? t.year : t.year - 1;
    return '$y-${(y + 1) % 100}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Exams & results', 'امتحانات اور نتائج'), actions: [
        IconButton(
          tooltip: Loc.t('Subjects', 'مضامین'),
          onPressed: () => push(context, const SubjectsScreen()),
          icon: Icon(Icons.menu_book_outlined, color: pal.gold),
        ),
      ]),
      floatingActionButton: Perm.canExams
          ? FloatingActionButton.extended(
              backgroundColor: pal.gold,
              foregroundColor: pal.onGold,
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New exam', 'نیا امتحان')),
            )
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : _list.isEmpty
              ? EmptyState(
                  icon: Icons.assignment_outlined,
                  title: Loc.t('No exam yet', 'ابھی کوئی امتحان نہیں'),
                  subtitle: Loc.t('First add subjects for each class (top right), then make an exam.', 'پہلے ہر کلاس کے مضامین شامل کریں (اوپر)، پھر امتحان بنائیں۔'),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                  for (final e in _list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PCard(
                        onTap: () => push(context, ExamScreen(exam: e)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(children: [
                          Icon(Icons.assignment_outlined, color: pal.gold),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(e.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                              Text([if (e.session.isNotEmpty) e.session, if (e.startDate != null) Fmt.date(e.startDate)].join(' · '),
                                  style: TextStyle(color: pal.muted, fontSize: 12)),
                            ]),
                          ),
                          if (e.status == 'closed') Pill(Loc.t('Closed', 'بند'), color: pal.muted, soft: pal.cardAlt),
                          if (Perm.canExams) IconButton(onPressed: () => _edit(e), icon: Icon(Icons.edit_outlined, color: pal.muted, size: 20)),
                        ]),
                      ),
                    ),
                ]),
    );
  }
}

// =====================================================================================================
// Aik exam: marks entry + result
// =====================================================================================================

class ExamScreen extends StatefulWidget {
  final Exam exam;
  const ExamScreen({super.key, required this.exam});

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  List<SchoolClass> _classes = [];
  String? _classId;
  List<Subject> _subjects = [];
  String? _subjectId;
  List<StudentSummary> _students = [];
  Map<String, Map<String, Mark>> _marks = {};
  final Map<String, TextEditingController> _ctl = {};
  final Map<String, bool> _absent = {};
  List<ResultRow> _result = [];
  bool _showResult = false;
  bool _loading = true;
  bool _busy = false;

  bool get _locked => widget.exam.status == 'closed' && !Perm.canExams;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final c = (await ClassRepo.all()).where((x) => x.studentCount > 0).toList();
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final subs = cid == null ? <Subject>[] : await SubjectRepo.forClass(cid);
    final sid = _subjectId != null && subs.any((x) => x.id == _subjectId) ? _subjectId : (subs.isEmpty ? null : subs.first.id);
    final st = cid == null ? <StudentSummary>[] : await StudentRepo.summaries(classId: cid);
    final marks = await ExamRepo.marksFor(widget.exam.id);
    final res = cid == null ? <ResultRow>[] : await ExamRepo.results(widget.exam.id, cid);
    if (!mounted) return;
    setState(() {
      _classes = c;
      _classId = cid;
      _subjects = subs;
      _subjectId = sid;
      _students = st;
      _marks = marks;
      _result = res;
      _loading = false;
    });
    _fill();
  }

  void _fill() {
    for (final s in _students) {
      final m = _subjectId == null ? null : _marks[s.student.id]?[_subjectId];
      final c = _ctl.putIfAbsent(s.student.id, () => TextEditingController());
      c.text = m == null || m.absent ? '' : Fmt.decimal(m.obtained);
      _absent[s.student.id] = m?.absent ?? false;
    }
    setState(() {});
  }

  Subject? get _subject => _subjects.where((s) => s.id == _subjectId).firstOrNull;

  Future<void> _save() async {
    final sub = _subject;
    if (sub == null) return;
    final values = <String, (double?, bool)>{};
    for (final s in _students) {
      final t = _ctl[s.student.id]?.text.trim() ?? '';
      values[s.student.id] = (t.isEmpty ? null : Fmt.toDouble(t), _absent[s.student.id] ?? false);
    }
    setState(() => _busy = true);
    try {
      await ExamRepo.saveMarks(widget.exam.id, sub, values);
      if (mounted) toast(context, Loc.t('${sub.name} marks saved', '${sub.name} کے نمبر محفوظ'));
      await _load();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  SchoolClass? get _cls => _classes.where((c) => c.id == _classId).firstOrNull;

  Future<Map<String, AttSummary>> _attendance() async {
    final out = <String, AttSummary>{};
    final t = Fmt.today();
    final from = Fmt.ymd(DateTime.utc(t.month >= 4 ? t.year : t.year - 1, 4, 1));
    for (final r in _result) {
      out[r.studentId] = await AttendanceRepo.studentSummary(r.studentId, from, Fmt.todayYmd());
    }
    return out;
  }

  Future<void> _printCards() async {
    final cls = _cls;
    if (cls == null) return;
    try {
      final b = await PdfMore.resultCards(widget.exam, cls, _result, _subjects, attendance: await _attendance());
      await PdfService.printPdf(b, 'Result cards ${cls.label}');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _printSheet() async {
    final cls = _cls;
    if (cls == null) return;
    try {
      final b = await PdfMore.classResultSheet(widget.exam, cls, _result, _subjects);
      await PdfService.printPdf(b, 'Result ${cls.label}');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _studentCard(ResultRow r) async {
    final cls = _cls;
    if (cls == null) return;
    final att = await _attendance();
    final b = await PdfMore.resultCards(widget.exam, cls, [r], _subjects, attendance: att);
    final ranked = _result.where((x) => x.complete).length;
    if (!mounted) return;
    final st = _students.where((s) => s.student.id == r.studentId).firstOrNull?.student;
    await showGymSheet<void>(
      context,
      title: '${r.name} · ${r.pct.toStringAsFixed(1)}%',
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final s in _subjects)
          if (r.marks[s.id] != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(s.name, style: TextStyle(color: pal.ink))),
                Text(r.marks[s.id]!.absent ? Loc.t('Absent', 'غیر حاضر') : '${Fmt.decimal(r.marks[s.id]!.obtained)} / ${Fmt.decimal(r.marks[s.id]!.total)}',
                    style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
              ]),
            ),
        Divider(color: pal.border),
        Text(Loc.t('Total ${Fmt.decimal(r.obtained)}/${Fmt.decimal(r.total)} · Grade ${r.grade} · Position ${Grades.ordinal(r.position)} of $ranked',
                'کل ${Fmt.decimal(r.obtained)}/${Fmt.decimal(r.total)} · گریڈ ${r.grade} · پوزیشن ${Grades.ordinal(r.position)}'),
            style: TextStyle(color: pal.gold, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        GoldButton(label: Loc.t('Print result card', 'رزلٹ کارڈ پرنٹ'), icon: Icons.print_outlined, onPressed: () => PdfService.printPdf(b, 'Result ${r.name}')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => PdfService.sharePdf(b, 'Result-${r.code}.pdf'),
          icon: Icon(Icons.share_outlined, color: pal.gold),
          label: Text(Loc.t('Share PDF (WhatsApp)', 'پی ڈی ایف بھیجیں'), style: TextStyle(color: pal.ink)),
        ),
        if (st != null && (st.phone.isNotEmpty || st.phone2.isNotEmpty))
          TextButton.icon(
            onPressed: () => Messaging.whatsApp(
              ctx,
              st.phone.isNotEmpty ? st.phone : st.phone2,
              'Assalam o Alaikum!\n${widget.exam.name} result of ${r.name} (${_cls?.label ?? ''}):\n'
              '${_subjects.where((s) => r.marks[s.id] != null).map((s) => '• ${s.name}: ${r.marks[s.id]!.absent ? 'Absent' : '${Fmt.decimal(r.marks[s.id]!.obtained)}/${Fmt.decimal(r.marks[s.id]!.total)}'}').join('\n')}\n'
              'Total: ${Fmt.decimal(r.obtained)}/${Fmt.decimal(r.total)} (${r.pct.toStringAsFixed(1)}%) · Grade ${r.grade} · Position ${Grades.ordinal(r.position)}\n— ${GymSettings.schoolName}',
            ),
            icon: Icon(Icons.chat_outlined, color: pal.gold),
            label: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں'), style: TextStyle(color: pal.ink)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sub = _subject;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(widget.exam.name, subtitle: widget.exam.session, actions: [
        if (_showResult && _result.any((r) => r.hasMarks)) ...[
          IconButton(tooltip: Loc.t('Result sheet', 'نتیجہ شیٹ'), onPressed: _printSheet, icon: Icon(Icons.table_chart_outlined, color: pal.gold)),
          IconButton(tooltip: Loc.t('All result cards', 'سب رزلٹ کارڈ'), onPressed: _printCards, icon: Icon(Icons.print_outlined, color: pal.gold)),
        ],
      ]),
      bottomNavigationBar: !_showResult && sub != null && !_locked && _students.isNotEmpty
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: GoldButton(label: Loc.t('Save ${sub.name} marks', '${sub.name} کے نمبر محفوظ'), icon: Icons.check_circle, busy: _busy, onPressed: _save),
              ),
            )
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              ChoiceChips<String>(
                options: [for (final c in _classes) (c.id, c.label)],
                value: _classId ?? '',
                onChanged: (v) {
                  _classId = v;
                  _subjectId = null;
                  _load();
                },
              ),
              const SizedBox(height: 10),
              ChoiceChips<bool>(
                options: [(false, Loc.t('Enter marks', 'نمبر لگائیں')), (true, Loc.t('Result', 'نتیجہ'))],
                value: _showResult,
                onChanged: (v) => setState(() => _showResult = v),
              ),
              const SizedBox(height: 10),
              if (_subjects.isEmpty)
                PCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(Loc.t('No subjects for this class yet.', 'اس کلاس کے ابھی مضامین نہیں۔'), style: TextStyle(color: pal.muted)),
                    const SizedBox(height: 8),
                    if (Perm.canExams)
                      GoldButton(
                        label: Loc.t('Add subjects', 'مضامین شامل کریں'),
                        icon: Icons.menu_book_outlined,
                        onPressed: () async {
                          await push(context, SubjectsScreen(classId: _classId));
                          _load();
                        },
                      ),
                  ]),
                )
              else if (!_showResult) ...[
                ChoiceChips<String>(
                  options: [for (final s in _subjects) (s.id, '${s.name} (${Fmt.decimal(s.totalMarks)})')],
                  value: _subjectId ?? '',
                  onChanged: (v) {
                    _subjectId = v;
                    _fill();
                  },
                ),
                if (_locked)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(Loc.t('This exam is closed. Ask the manager to change marks.', 'یہ امتحان بند ہے۔ نمبر بدلنے کے لیے مینیجر سے کہیں۔'),
                        style: TextStyle(color: pal.amber)),
                  ),
                const SizedBox(height: 10),
                for (final s in _students)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PCard(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      child: Row(children: [
                        SizedBox(width: 30, child: Text(s.student.rollNo.isEmpty ? '-' : s.student.rollNo, style: TextStyle(color: pal.muted, fontWeight: FontWeight.w700))),
                        Expanded(child: Text(s.student.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700))),
                        SizedBox(
                          width: 78,
                          child: TextField(
                            controller: _ctl[s.student.id],
                            enabled: !_locked && !(_absent[s.student.id] ?? false),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            textAlign: TextAlign.center,
                            decoration: ThemeManager.field('/ ${Fmt.decimal(sub?.totalMarks ?? 100)}'),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: Loc.t('Absent', 'غیر حاضر'),
                          child: FilterChip(
                            label: const Text('Abs'),
                            selected: _absent[s.student.id] ?? false,
                            selectedColor: pal.redSoft,
                            onSelected: _locked ? null : (v) => setState(() => _absent[s.student.id] = v),
                          ),
                        ),
                      ]),
                    ),
                  ),
              ] else ...[
                if (!_result.any((r) => r.hasMarks))
                  PCard(child: Text(Loc.t('No marks entered yet', 'ابھی کوئی نمبر نہیں لگے'), style: TextStyle(color: pal.muted)))
                else ...[
                  () {
                    final w = _result.where((r) => r.hasMarks).toList();
                    final pass = w.where((r) => r.passed).length;
                    final avg = w.fold<double>(0, (a, r) => a + r.pct) / w.length;
                    return PCard(
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        Pill(Loc.t('${w.length} students', '${w.length} طلبہ'), color: pal.ink, soft: pal.cardAlt),
                        Pill(Loc.t('Pass $pass', 'پاس $pass'), color: pal.green, soft: pal.greenSoft),
                        Pill(Loc.t('Fail ${w.length - pass}', 'فیل ${w.length - pass}'), color: pal.red, soft: pal.redSoft),
                        Pill(Loc.t('Average ${avg.toStringAsFixed(1)}%', 'اوسط ${avg.toStringAsFixed(1)}%'), color: pal.gold, soft: pal.goldSoft),
                      ]),
                    );
                  }(),
                  const SizedBox(height: 8),
                  for (final r in _result)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: PCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        onTap: r.hasMarks ? () => _studentCard(r) : null,
                        child: Row(children: [
                          Container(
                            width: 38,
                            height: 38,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: r.position >= 1 && r.position <= 3 ? pal.goldSoft : pal.cardAlt,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(r.position == 0 ? '-' : Grades.ordinal(r.position),
                                style: TextStyle(color: r.position >= 1 && r.position <= 3 ? pal.gold : pal.muted, fontWeight: FontWeight.w900, fontSize: 12)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(r.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                              Text(
                                  !r.hasMarks
                                      ? Loc.t('No marks', 'نمبر نہیں')
                                      : '${Fmt.decimal(r.obtained)} / ${Fmt.decimal(r.total)}'
                                          '${r.missing > 0 ? Loc.t(' · ${r.missing} subject(s) missing', ' · ${r.missing} مضمون باقی') : ''}',
                                  style: TextStyle(color: r.missing > 0 ? pal.amber : pal.muted, fontSize: 12)),
                            ]),
                          ),
                          if (r.hasMarks)
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text('${r.pct.toStringAsFixed(1)}%', style: TextStyle(color: r.passed ? pal.green : pal.red, fontWeight: FontWeight.w900)),
                              Text(r.grade, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                            ]),
                        ]),
                      ),
                    ),
                ],
              ],
            ]),
    );
  }
}

// =====================================================================================================
// Subjects (class-wise)
// =====================================================================================================

class SubjectsScreen extends StatefulWidget {
  final String? classId;
  const SubjectsScreen({super.key, this.classId});

  @override
  State<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends State<SubjectsScreen> {
  List<SchoolClass> _classes = [];
  String? _classId;
  List<Subject> _list = [];
  List<Staff> _teachers = [];

  @override
  void initState() {
    super.initState();
    _classId = widget.classId;
    _load();
  }

  Future<void> _load() async {
    final c = await ClassRepo.all(activeOnly: true);
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final l = cid == null ? <Subject>[] : await SubjectRepo.forClass(cid);
    final t = await StaffRepo.all();
    if (!mounted) return;
    setState(() {
      _classes = c;
      _classId = cid;
      _list = l;
      _teachers = t;
    });
  }

  Future<void> _edit([Subject? s]) async {
    final cid = _classId;
    if (cid == null) return;
    final name = TextEditingController(text: s?.name ?? '');
    final total = TextEditingController(text: Fmt.decimal(s?.totalMarks ?? 100));
    String? teacher = s?.teacherId;
    String? error;
    await showGymSheet<void>(
      context,
      title: s == null ? Loc.t('Add subject', 'مضمون شامل') : Loc.t('Edit subject', 'مضمون میں تبدیلی'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, decoration: ThemeManager.field(Loc.t('Subject name', 'مضمون کا نام'), icon: Icons.menu_book_outlined)),
          const SizedBox(height: 10),
          TextField(controller: total, keyboardType: TextInputType.number, decoration: ThemeManager.field(Loc.t('Total marks', 'کل نمبر'), icon: Icons.numbers)),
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
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              try {
                await SubjectRepo.save(Subject(
                    id: s?.id ?? '', classId: cid, name: name.text, totalMarks: Fmt.toDouble(total.text), sort: s?.sort ?? _list.length, teacherId: teacher));
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                setS(() => error = _err(e));
              }
            },
          ),
          if (s != null)
            TextButton.icon(
              onPressed: () async {
                await SubjectRepo.delete(s.id);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: Icon(Icons.delete_outline, color: pal.red),
              label: Text(Loc.t('Delete subject', 'مضمون مٹائیں'), style: TextStyle(color: pal.red)),
            ),
        ]),
      ),
    );
    _load();
  }

  Future<void> _copy() async {
    final cid = _classId;
    if (cid == null) return;
    final picked = <String>{};
    final ok = await showGymSheet<bool>(
      context,
      title: Loc.t('Copy these subjects to', 'یہ مضامین ان کلاسوں میں'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in _classes.where((c) => c.id != cid))
              FilterChip(
                label: Text(c.label),
                selected: picked.contains(c.id),
                selectedColor: pal.goldSoft,
                onSelected: (v) => setS(() => v ? picked.add(c.id) : picked.remove(c.id)),
              ),
          ]),
          const SizedBox(height: 12),
          GoldButton(label: Loc.t('Copy', 'کاپی کریں'), onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || picked.isEmpty) return;
    final n = await SubjectRepo.copyTo(cid, picked.toList());
    if (mounted) toast(context, Loc.t('$n subjects added', '$n مضامین شامل'));
  }

  @override
  Widget build(BuildContext context) {
    final can = Perm.canExams;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Subjects', 'مضامین'), actions: [
        if (can && _list.isNotEmpty)
          IconButton(tooltip: Loc.t('Copy to other classes', 'دوسری کلاسوں میں'), onPressed: _copy, icon: Icon(Icons.copy_all_outlined, color: pal.gold)),
      ]),
      floatingActionButton: can && _classId != null
          ? FloatingActionButton.extended(
              backgroundColor: pal.gold, foregroundColor: pal.onGold, onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text(Loc.t('Subject', 'مضمون')))
          : null,
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        ChoiceChips<String>(
          options: [for (final c in _classes) (c.id, c.label)],
          value: _classId ?? '',
          onChanged: (v) {
            _classId = v;
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (_list.isEmpty && can)
          GoldButton(
            label: Loc.t('Add common subjects', 'عام مضامین شامل کریں'),
            icon: Icons.auto_awesome,
            onPressed: () async {
              await SubjectRepo.addDefaults(_classId!);
              _load();
            },
          ),
        for (final s in _list)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PCard(
              onTap: can ? () => _edit(s) : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Expanded(child: Text(s.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700))),
                if (s.teacherId != null)
                  Text('${_teachers.where((t) => t.id == s.teacherId).firstOrNull?.name ?? ''}  ', style: TextStyle(color: pal.muted, fontSize: 12)),
                Pill(Fmt.decimal(s.totalMarks), color: pal.gold, soft: pal.goldSoft),
              ]),
            ),
          ),
      ]),
    );
  }
}
