import 'dart:typed_data';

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
import '../widgets/contact_pick_button.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';
import 'student_form_screen.dart';

String _err(Object e) => e is ArgumentError ? '${e.message}' : '$e';

// =====================================================================================================
// Admission enquiries
// =====================================================================================================

class EnquiriesScreen extends StatefulWidget {
  const EnquiriesScreen({super.key});

  @override
  State<EnquiriesScreen> createState() => _EnquiriesScreenState();
}

class _EnquiriesScreenState extends State<EnquiriesScreen> with AutoRefresh {
  List<Enquiry> _list = [];
  bool _openOnly = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final l = await EnquiryRepo.all(openOnly: _openOnly);
    if (mounted) setState(() => _list = l);
  }

  Future<void> _edit([Enquiry? e]) async {
    final name = TextEditingController(text: e?.name ?? '');
    final father = TextEditingController(text: e?.fatherName ?? '');
    final phone = TextEditingController(text: e?.phone ?? '');
    final cls = TextEditingController(text: e?.classWanted ?? '');
    final source = TextEditingController(text: e?.source ?? '');
    final notes = TextEditingController(text: e?.notes ?? '');
    DateTime? follow = Fmt.parseYmd(e?.followUp) ?? (e == null ? Fmt.today().add(const Duration(days: 3)) : null);
    var status = e?.status ?? 'new';
    String? error;
    await showGymSheet<void>(
      context,
      title: e == null ? Loc.t('New enquiry', 'نئی انکوائری') : Loc.t('Enquiry', 'انکوائری'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: ThemeManager.field(Loc.t('Child name *', 'بچے کا نام *'), icon: Icons.child_care)),
          const SizedBox(height: 10),
          TextField(controller: father, textCapitalization: TextCapitalization.words, decoration: ThemeManager.field(Loc.t('Father name', 'والد کا نام'), icon: Icons.person_outline)),
          const SizedBox(height: 10),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: ThemeManager.field(Loc.t('Phone', 'فون'), icon: Icons.phone_outlined, suffix: ContactPickButton(phone: phone, name: father))),
          const SizedBox(height: 10),
          TextField(controller: cls, decoration: ThemeManager.field(Loc.t('Class wanted', 'کس کلاس میں'), icon: Icons.class_outlined)),
          const SizedBox(height: 10),
          TextField(controller: source, decoration: ThemeManager.field(Loc.t('How they heard (banner, friend…)', 'کیسے پتا چلا (بینر، دوست…)'), icon: Icons.campaign_outlined)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: follow == null
                  ? OutlinedButton.icon(
                      onPressed: () => setS(() => follow = Fmt.today().add(const Duration(days: 3))),
                      icon: Icon(Icons.event, color: pal.gold),
                      label: Text(Loc.t('Set follow-up date', 'فالو اپ تاریخ'), style: TextStyle(color: pal.ink)))
                  : DateField(label: Loc.t('Follow-up', 'فالو اپ'), value: follow!, onChanged: (d) => setS(() => follow = d)),
            ),
            if (follow != null) IconButton(onPressed: () => setS(() => follow = null), icon: Icon(Icons.close, color: pal.muted)),
          ]),
          const SizedBox(height: 10),
          ChoiceChips<String>(
            options: [for (final s in Enquiry.statuses) (s, Enquiry.statusLabel(s))],
            value: status,
            onChanged: (v) => setS(() => status = v),
          ),
          const SizedBox(height: 10),
          TextField(controller: notes, maxLines: 2, decoration: ThemeManager.field(Loc.t('Notes (fee told, visit…)', 'نوٹس (فیس بتائی، وزٹ…)'), icon: Icons.notes)),
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              try {
                await EnquiryRepo.save(Enquiry(
                  id: e?.id ?? '',
                  name: name.text,
                  fatherName: father.text,
                  phone: phone.text,
                  classWanted: cls.text,
                  date: e?.date ?? Fmt.todayYmd(),
                  followUp: follow == null ? null : Fmt.ymd(follow!),
                  source: source.text,
                  status: status,
                  notes: notes.text,
                  studentId: e?.studentId,
                ));
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (x) {
                setS(() => error = _err(x));
              }
            },
          ),
          if (e != null && Perm.canManage)
            TextButton.icon(
              onPressed: () async {
                await EnquiryRepo.delete(e.id);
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

  @override
  Widget build(BuildContext context) {
    final today = Fmt.todayYmd();
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Admission enquiries', 'داخلہ انکوائری'), subtitle: '${_list.length}'),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: pal.gold,
        foregroundColor: pal.onGold,
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(Loc.t('Enquiry', 'انکوائری')),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        ChoiceChips<bool>(
          options: [(true, Loc.t('Open', 'کھلی')), (false, Loc.t('All', 'سب'))],
          value: _openOnly,
          onChanged: (v) {
            _openOnly = v;
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (_list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: EmptyState(icon: Icons.contact_phone_outlined, title: Loc.t('No enquiry', 'کوئی انکوائری نہیں')),
          ),
        for (final e in _list)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: PCard(
              onTap: () => _edit(e),
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                      Text(
                        [if (e.fatherName.isNotEmpty) 's/o ${e.fatherName}', if (e.classWanted.isNotEmpty) e.classWanted, Fmt.date(e.date)].join(' · '),
                        style: TextStyle(color: pal.muted, fontSize: 12),
                      ),
                    ]),
                  ),
                  Pill(
                    Enquiry.statusLabel(e.status),
                    color: e.status == 'admitted' ? pal.green : (e.status == 'closed' ? pal.muted : pal.blue),
                    soft: e.status == 'admitted' ? pal.greenSoft : (e.status == 'closed' ? pal.cardAlt : pal.blueSoft),
                  ),
                ]),
                if (e.followUp != null && e.open)
                  Text(Loc.t('Follow-up: ${Fmt.date(e.followUp)}', 'فالو اپ: ${Fmt.date(e.followUp)}'),
                      style: TextStyle(color: e.followUp!.compareTo(today) <= 0 ? pal.red : pal.amber, fontSize: 12.5, fontWeight: FontWeight.w700)),
                if (e.notes.isNotEmpty) Text(e.notes, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink, fontSize: 12.5)),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (e.phone.isNotEmpty) IconButton(onPressed: () => Messaging.call(context, e.phone), icon: Icon(Icons.call_outlined, color: pal.gold, size: 20)),
                  if (e.phone.isNotEmpty)
                    IconButton(
                      onPressed: () => Messaging.whatsApp(context, e.phone,
                          'Assalam o Alaikum!\nThank you for your interest in ${GymSettings.schoolName}. Admissions are open${e.classWanted.isEmpty ? '' : ' for ${e.classWanted}'}. You are welcome to visit the school.\n— ${GymSettings.schoolName}'),
                      icon: Icon(Icons.chat_outlined, color: pal.gold, size: 20),
                    ),
                  if (e.open)
                    TextButton.icon(
                      onPressed: () => push(context, StudentFormScreen(enquiry: e)),
                      icon: Icon(Icons.how_to_reg, color: pal.green, size: 18),
                      label: Text(Loc.t('Admit', 'داخلہ دیں'), style: TextStyle(color: pal.green, fontWeight: FontWeight.w800)),
                    ),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}

// =====================================================================================================
// Notices
// =====================================================================================================

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});

  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> with AutoRefresh {
  List<Notice> _list = [];
  List<SchoolClass> _classes = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final l = await NoticeRepo.all();
    final c = await ClassRepo.all(activeOnly: true);
    if (!mounted) return;
    setState(() {
      _list = l;
      _classes = c;
    });
  }

  Future<void> _compose() async {
    final title = TextEditingController();
    final body = TextEditingController();
    var audience = 'all';
    String? classId = _classes.isEmpty ? null : _classes.first.id;
    String? error;
    const presets = <(String, String)>[
      ('Holiday', 'The school will remain closed on ____ due to ____. Classes will resume on ____.'),
      ('Parent-teacher meeting', 'A parent-teacher meeting will be held on ____ at ____. Your presence is requested.'),
      ('Fee reminder', 'Kindly clear the fee dues before ____ to avoid a late fine.'),
      ('Exams', 'The ____ exams will start from ____. The date sheet will be shared soon.'),
    ];
    final id = await showGymSheet<String>(
      context,
      title: Loc.t('New notice', 'نیا نوٹس'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in presets)
              ActionChip(
                label: Text(p.$1),
                onPressed: () => setS(() {
                  title.text = p.$1;
                  body.text = p.$2;
                }),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(controller: title, decoration: ThemeManager.field(Loc.t('Title', 'عنوان'), icon: Icons.title)),
          const SizedBox(height: 10),
          TextField(controller: body, maxLines: 5, decoration: ThemeManager.field(Loc.t('Message', 'پیغام'), icon: Icons.notes)),
          const SizedBox(height: 10),
          ChoiceChips<String>(
            options: [('all', Loc.t('All parents', 'سب والدین')), ('class', Loc.t('One class', 'ایک کلاس')), ('staff', Loc.t('Staff', 'اسٹاف'))],
            value: audience,
            onChanged: (v) => setS(() => audience = v),
          ),
          if (audience == 'class' && _classes.isNotEmpty) ...[
            const SizedBox(height: 10),
            ChoiceChips<String>(
              options: [for (final c in _classes) (c.id, c.label)],
              value: classId ?? '',
              onChanged: (v) => setS(() => classId = v),
            ),
          ],
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save & send', 'محفوظ کریں اور بھیجیں'),
            icon: Icons.send,
            onPressed: () async {
              try {
                final nid = await NoticeRepo.create(
                    title: title.text, body: body.text, audience: audience, classId: audience == 'class' ? classId : null);
                if (ctx.mounted) Navigator.pop(ctx, nid);
              } catch (e) {
                setS(() => error = _err(e));
              }
            },
          ),
        ]),
      ),
    );
    await _load();
    if (id == null || !mounted) return;
    final n = _list.where((x) => x.id == id).firstOrNull;
    if (n != null) await push(context, NoticeSendScreen(notice: n));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Notices', 'نوٹس')),
      floatingActionButton: Perm.canNotices
          ? FloatingActionButton.extended(
              backgroundColor: pal.gold, foregroundColor: pal.onGold, onPressed: _compose, icon: const Icon(Icons.campaign), label: Text(Loc.t('Notice', 'نوٹس')))
          : null,
      body: _list.isEmpty
          ? EmptyState(icon: Icons.campaign_outlined, title: Loc.t('No notice yet', 'ابھی کوئی نوٹس نہیں'))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
              for (final n in _list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PCard(
                    onTap: () => push(context, NoticeSendScreen(notice: n)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(n.title, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800))),
                        Text(Fmt.date(n.date), style: TextStyle(color: pal.muted, fontSize: 12)),
                      ]),
                      if (n.body.isNotEmpty) Text(n.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: pal.ink)),
                      const SizedBox(height: 4),
                      Text(
                        n.audience == 'class'
                            ? Loc.t('To: ${n.className}', 'برائے: ${n.className}')
                            : (n.audience == 'staff' ? Loc.t('To: staff', 'برائے: اسٹاف') : Loc.t('To: all parents', 'برائے: سب والدین')),
                        style: TextStyle(color: pal.gold, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}

/// Notice bhejna: WhatsApp group mein share, ya har ghar ko aik aik kar ke.
class NoticeSendScreen extends StatefulWidget {
  final Notice notice;
  const NoticeSendScreen({super.key, required this.notice});

  @override
  State<NoticeSendScreen> createState() => _NoticeSendScreenState();
}

class _NoticeSendScreenState extends State<NoticeSendScreen> {
  List<(String, String)> _to = [];
  final Set<int> _sent = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    NoticeRepo.recipients(widget.notice.audience, classId: widget.notice.classId).then((l) {
      if (mounted) {
        setState(() {
          _to = l;
          _loaded = true;
        });
      }
    });
  }

  String get _text => Messaging.noticeText(widget.notice.title, widget.notice.body);

  @override
  Widget build(BuildContext context) {
    final n = widget.notice;
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(n.title, subtitle: Loc.t('Sent ${_sent.length} of ${_to.length}', '${_to.length} میں سے ${_sent.length} کو بھیجا'), actions: [
        if (Perm.canNotices)
          IconButton(
            onPressed: () async {
              if (!await confirm(context, Loc.t('Delete notice?', 'نوٹس مٹائیں؟'), n.title, danger: true, yes: Loc.t('Delete', 'مٹائیں'))) return;
              await NoticeRepo.delete(n.id);
              if (context.mounted) Navigator.pop(context);
            },
            icon: Icon(Icons.delete_outline, color: pal.red),
          ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        PCard(color: pal.cardAlt, child: Text(_text, style: TextStyle(color: pal.ink))),
        const SizedBox(height: 12),
        GoldButton(
          label: Loc.t('Share to WhatsApp group', 'واٹس ایپ گروپ میں بھیجیں'),
          icon: Icons.share,
          onPressed: () => Messaging.share(context, _text, subject: n.title),
        ),
        SectionTitle(Loc.t('Or send one by one (${_to.length})', 'یا ایک ایک کر کے (${_to.length})')),
        if (!_loaded) Center(child: CircularProgressIndicator(color: pal.gold)),
        for (var i = 0; i < _to.length; i++)
          PCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
            child: ListTile(
              dense: true,
              title: Text(_to[i].$1, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
              subtitle: Text(_to[i].$2, style: TextStyle(color: pal.muted, fontSize: 12)),
              trailing: IconButton(
                icon: Icon(_sent.contains(i) ? Icons.mark_chat_read : Icons.chat_outlined, color: _sent.contains(i) ? pal.green : pal.gold),
                onPressed: () async {
                  await Messaging.whatsApp(context, _to[i].$2, _text);
                  if (mounted) setState(() => _sent.add(i));
                },
              ),
            ),
          ),
      ]),
    );
  }
}

// =====================================================================================================
// ID cards (class-wise)
// =====================================================================================================

class IdCardsScreen extends StatefulWidget {
  const IdCardsScreen({super.key});

  @override
  State<IdCardsScreen> createState() => _IdCardsScreenState();
}

class _IdCardsScreenState extends State<IdCardsScreen> {
  List<SchoolClass> _classes = [];
  String? _classId;
  List<StudentSummary> _students = [];
  final Set<String> _picked = {};
  final _session = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final t = Fmt.today();
    final y = t.month >= 4 ? t.year : t.year - 1;
    _session.text = '$y-${(y + 1) % 100}';
    _load();
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = (await ClassRepo.all()).where((x) => x.studentCount > 0).toList();
    final cid = _classId != null && c.any((x) => x.id == _classId) ? _classId : (c.isEmpty ? null : c.first.id);
    final st = cid == null ? <StudentSummary>[] : await StudentRepo.summaries(classId: cid);
    if (!mounted) return;
    setState(() {
      _classes = c;
      _classId = cid;
      _students = st;
      _picked
        ..clear()
        ..addAll(st.map((e) => e.student.id));
    });
  }

  Future<void> _print() async {
    final list = _students.where((s) => _picked.contains(s.student.id)).toList();
    if (list.isEmpty) return;
    setState(() => _busy = true);
    try {
      final photos = <String, String?>{for (final s in list) s.student.id: s.student.hasPhoto ? await StudentRepo.photo(s.student.id) : null};
      final b = await PdfMore.idCards(list, photos, session: _session.text.trim());
      await PdfService.printPdf(b, 'ID cards');
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Student ID cards', 'طلبہ کے آئی ڈی کارڈ')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: GoldButton(label: Loc.t('Print ${_picked.length} cards', '${_picked.length} کارڈ پرنٹ'), icon: Icons.badge, busy: _busy, onPressed: _picked.isEmpty ? null : _print),
        ),
      ),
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
        TextField(controller: _session, decoration: ThemeManager.field(Loc.t('Session on card', 'کارڈ پر سیشن'), icon: Icons.date_range)),
        const SizedBox(height: 6),
        Text(Loc.t('10 cards per A4 page (credit-card size). Add photos in each student\'s profile. School logo = Settings > watermark.',
                'ایک A4 پر 10 کارڈ۔ تصویر طالب علم کی پروفائل میں لگائیں۔ لوگو = سیٹنگز > واٹر مارک۔'),
            style: TextStyle(color: pal.muted, fontSize: 12)),
        const SizedBox(height: 6),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _picked.length == _students.length && _students.isNotEmpty,
          onChanged: (v) => setState(() {
            _picked.clear();
            if (v == true) _picked.addAll(_students.map((e) => e.student.id));
          }),
          title: Text(Loc.t('Select all', 'سب منتخب'), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
        ),
        for (final s in _students)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _picked.contains(s.student.id),
            onChanged: (v) => setState(() => v == true ? _picked.add(s.student.id) : _picked.remove(s.student.id)),
            title: Text(s.student.name, style: TextStyle(color: pal.ink)),
            subtitle: Text('${s.student.code}${s.student.hasPhoto ? '' : ' · ${Loc.t('no photo', 'تصویر نہیں')}'}',
                style: TextStyle(color: s.student.hasPhoto ? pal.muted : pal.amber, fontSize: 12)),
          ),
      ]),
    );
  }
}

// =====================================================================================================
// Student ke kaghazat (profile ke menu se)
// =====================================================================================================

Future<void> _showPdf(BuildContext context, String title, Future<Uint8List> Function() build, String file) async {
  try {
    final b = await build();
    if (!context.mounted) return;
    await showGymSheet<void>(
      context,
      title: title,
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GoldButton(label: Loc.t('Print', 'پرنٹ'), icon: Icons.print_outlined, onPressed: () => PdfService.printPdf(b, title)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => PdfService.sharePdf(b, file),
          icon: Icon(Icons.share_outlined, color: pal.gold),
          label: Text(Loc.t('Share PDF (WhatsApp)', 'پی ڈی ایف بھیجیں (واٹس ایپ)'), style: TextStyle(color: pal.ink)),
        ),
      ]),
    );
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}

/// Student profile ka "Documents" menu.
Future<void> showStudentDocuments(BuildContext context, StudentSummary s) async {
  final st = s.student;
  await showGymSheet<void>(
    context,
    title: Loc.t('Documents · ${st.name}', 'کاغذات · ${st.name}'),
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _docTile(ctx, Icons.insights_outlined, Loc.t('Progress report (parents)', 'پروگریس رپورٹ (والدین)'),
          Loc.t('Fee, attendance and latest result on one page', 'فیس، حاضری اور تازہ نتیجہ ایک صفحے پر'), () async {
        Navigator.pop(ctx);
        await _showPdf(context, Loc.t('Progress report', 'پروگریس رپورٹ'), () => buildParentReport(s), 'Report-${st.code}.pdf');
      }),
      _docTile(ctx, Icons.badge_outlined, Loc.t('ID card', 'آئی ڈی کارڈ'), '', () async {
        Navigator.pop(ctx);
        final photo = st.hasPhoto ? await StudentRepo.photo(st.id) : null;
        if (!context.mounted) return;
        await _showPdf(context, Loc.t('ID card', 'آئی ڈی کارڈ'), () => PdfMore.idCards([s], {st.id: photo}), 'ID-${st.code}.pdf');
      }),
      _docTile(ctx, Icons.verified_outlined, Loc.t('Character certificate', 'کریکٹر سرٹیفکیٹ'), '', () async {
        Navigator.pop(ctx);
        final conduct = await _askText(context, Loc.t('Character', 'کردار'), 'good', const ['very good', 'good', 'excellent']);
        if (conduct == null || !context.mounted) return;
        await _showPdf(context, Loc.t('Character certificate', 'کریکٹر سرٹیفکیٹ'),
            () => PdfMore.characterCertificate(st, className: s.className, conduct: conduct), 'Character-${st.code}.pdf');
      }),
      _docTile(ctx, Icons.logout, Loc.t('School leaving certificate', 'اسکول لیونگ سرٹیفکیٹ'), '', () async {
        Navigator.pop(ctx);
        await _leaving(context, s);
      }),
      if (s.dues > 0)
        _docTile(ctx, Icons.chat_outlined, Loc.t('Fee reminder on WhatsApp', 'واٹس ایپ فیس یاد دہانی'), Fmt.money(s.dues), () async {
          Navigator.pop(ctx);
          await sendDuesReminder(context, s);
        }),
    ]),
  );
}

Widget _docTile(BuildContext ctx, IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: pal.gold),
      title: Text(title, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
      subtitle: sub.isEmpty ? null : Text(sub, style: TextStyle(color: pal.muted, fontSize: 12)),
      trailing: Icon(Icons.chevron_right, color: pal.muted),
      onTap: onTap,
    );

Future<String?> _askText(BuildContext context, String title, String initial, List<String> presets) {
  final c = TextEditingController(text: initial);
  return showGymSheet<String>(
    context,
    title: title,
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [for (final p in presets) ActionChip(label: Text(p), onPressed: () => c.text = p)]),
      const SizedBox(height: 10),
      TextField(controller: c, decoration: ThemeManager.field(title)),
      const SizedBox(height: 12),
      GoldButton(label: Loc.t('Make', 'بنائیں'), onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? initial : c.text.trim())),
    ]),
  );
}

Future<void> _leaving(BuildContext context, StudentSummary s) async {
  final st = s.student;
  final reason = TextEditingController(text: 'Parents\' wish');
  final conduct = TextEditingController(text: 'Good');
  final no = TextEditingController();
  var date = Fmt.parseYmd(st.leftOn) ?? Fmt.today();
  var markLeft = st.isActive;
  final ok = await showGymSheet<bool>(
    context,
    title: Loc.t('School leaving certificate', 'اسکول لیونگ سرٹیفکیٹ'),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s.dues > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(Loc.t('Fee dues pending: ${Fmt.money(s.dues)}', 'فیس بقایا: ${Fmt.money(s.dues)}'), style: TextStyle(color: pal.red, fontWeight: FontWeight.w800)),
          ),
        DateField(label: Loc.t('Leaving date', 'تاریخ اخراج'), value: date, onChanged: (d) => setS(() => date = d)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in const ['Parents\' wish', 'Shifted to another city', 'Passed out', 'Admission in another school'])
            ActionChip(label: Text(p), onPressed: () => setS(() => reason.text = p)),
        ]),
        const SizedBox(height: 10),
        TextField(controller: reason, decoration: ThemeManager.field(Loc.t('Reason', 'وجہ'), icon: Icons.help_outline)),
        const SizedBox(height: 10),
        TextField(controller: conduct, decoration: ThemeManager.field(Loc.t('Conduct', 'کردار'), icon: Icons.verified_outlined)),
        const SizedBox(height: 10),
        TextField(controller: no, decoration: ThemeManager.field(Loc.t('Certificate no (optional)', 'سرٹیفکیٹ نمبر'), icon: Icons.numbers)),
        if (st.isActive)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: markLeft,
            onChanged: (v) => setS(() => markLeft = v ?? false),
            title: Text(Loc.t('Also mark student as "Left"', 'طالب علم کو "چھوڑ گیا" بھی کریں'), style: TextStyle(color: pal.ink)),
          ),
        const SizedBox(height: 10),
        GoldButton(label: Loc.t('Make certificate', 'سرٹیفکیٹ بنائیں'), onPressed: () => Navigator.pop(ctx, true)),
      ]),
    ),
  );
  if (ok != true || !context.mounted) return;
  if (markLeft && st.isActive) await StudentRepo.setStatus(st.id, 'left');
  if (!context.mounted) return;
  await _showPdf(
    context,
    Loc.t('Leaving certificate', 'لیونگ سرٹیفکیٹ'),
    () => PdfMore.leavingCertificate(st,
        className: s.className,
        leavingDate: Fmt.ymd(date),
        reason: reason.text.trim(),
        conduct: conduct.text.trim(),
        certificateNo: no.text.trim(),
        duesClear: s.dues <= 0),
    'Leaving-${st.code}.pdf',
  );
}
