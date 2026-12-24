import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/csv_io.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/desktop_layout.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';
import 'home_shell.dart';
import 'import_screen.dart';
import 'student_form_screen.dart';
import 'student_profile_screen.dart';

/// Sab students: class filter, search, baqaya.
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> with AutoRefresh {
  final _q = TextEditingController();
  List<StudentSummary> _all = [];
  List<SchoolClass> _classes = [];
  String? _classId;
  String _filter = 'active'; // active / dues / left / passed / all
  bool _loading = true;
  Map<String, int> _dups = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final status = switch (_filter) {
      'left' => 'left',
      'passed' => 'passed',
      'all' => '',
      _ => 'active',
    };
    final l = await StudentRepo.summaries(classId: _classId, status: status);
    final c = await ClassRepo.all();
    final d = await StudentRepo.duplicateCodes();
    if (!mounted) return;
    setState(() {
      _dups = d;
      _all = l;
      _classes = c;
      _loading = false;
    });
  }

  List<StudentSummary> get _shown {
    var l = _all;
    if (_filter == 'dues') l = l.where((e) => e.dues > 0).toList();
    final t = _q.text.trim().toLowerCase();
    if (t.isEmpty) return l;
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    return l.where((e) {
      final s = e.student;
      return s.name.toLowerCase().contains(t) ||
          s.fatherName.toLowerCase().contains(t) ||
          s.code.toLowerCase().contains(t) ||
          s.rollNo == t ||
          (digits.length >= 3 && (s.phone.contains(digits) || s.phone2.contains(digits)));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    final dues = list.fold<double>(0, (a, e) => a + e.dues);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Students', 'طلبہ'),
          subtitle: Loc.t('${list.length} shown · dues ${Fmt.money(dues)}', '${list.length} · بقایا ${Fmt.money(dues)}'),
          actions: [
            PopupMenuButton<String>(
              color: pal.card,
              icon: Icon(Icons.more_vert, color: pal.gold),
              onSelected: (v) async {
                if (v == 'export') {
                  final status = switch (_filter) { 'left' => 'left', 'passed' => 'passed', 'all' => '', _ => 'active' };
                  try {
                    final m = await CsvExports.students(classId: _classId, status: status);
                    if (context.mounted) toast(context, m);
                  } catch (e) {
                    if (context.mounted) toast(context, '$e');
                  }
                }
                if (v == 'import' && context.mounted) await push(context, const ImportStudentsScreen());
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'export', child: Text(Loc.t('Export to Excel (CSV)', 'ایکسل میں (CSV)'))),
                if (Perm.canManage) PopupMenuItem(value: 'import', child: Text(Loc.t('Import from Excel (CSV)', 'ایکسل سے امپورٹ (CSV)'))),
              ],
            ),
            const SyncBadge(),
            const SizedBox(width: 6),
          ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: pal.gold,
        foregroundColor: pal.onGold,
        onPressed: () => push(context, StudentFormScreen(classId: _classId)),
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(Loc.t('New admission', 'نیا داخلہ')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                onChanged: (_) => setState(() {}),
                decoration: ThemeManager.field(Loc.t('Search name, father, Adm. No, phone', 'نام، والد، داخلہ نمبر، فون'), icon: Icons.search,
                    suffix: _q.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_q.clear),
                          )),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<String?>(
                key: ValueKey('f-${_classes.length}-$_classId'),
                initialValue: _classes.any((c) => c.id == _classId) ? _classId : null,
                isExpanded: true,
                dropdownColor: pal.card,
                decoration: ThemeManager.field(Loc.t('Class', 'کلاس')),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(Loc.t('All', 'سب'))),
                  for (final c in _classes) DropdownMenuItem<String?>(value: c.id, child: Text(c.label, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  _classId = v;
                  _load();
                },
              ),
            ),
          ]),
        ),
        if (_dups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: PCard(
              borderColor: pal.amber.withValues(alpha: 0.7),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(children: [
                Icon(Icons.warning_amber_rounded, color: pal.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    Loc.t('Same admission no on more than one student (made on two devices): ${_dups.keys.take(4).join(', ')}',
                        'ایک داخلہ نمبر ایک سے زیادہ طلبہ پر (دو ڈیوائسز پر بنے): ${_dups.keys.take(4).join('، ')}'),
                    style: TextStyle(color: pal.ink, fontSize: 12.5),
                  ),
                ),
                if (Perm.canManage)
                  TextButton(
                    onPressed: () async {
                      final n = await StudentRepo.fixDuplicateCodes();
                      if (context.mounted) toast(context, Loc.t('$n admission no changed', '$n داخلہ نمبر بدلے'));
                    },
                    child: Text(Loc.t('Fix', 'درست کریں'), style: TextStyle(color: pal.gold, fontWeight: FontWeight.w800)),
                  ),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: ChoiceChips<String>(
            options: [
              ('active', Loc.t('Active', 'فعال')),
              ('dues', Loc.t('With dues', 'بقایا والے')),
              ('left', Loc.t('Left', 'چھوڑ گئے')),
              ('passed', Loc.t('Passed out', 'فارغ')),
              ('all', Loc.t('All', 'سب')),
            ],
            value: _filter,
            onChanged: (v) {
              _filter = v;
              _load();
            },
          ),
        ),
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: pal.gold))
              : list.isEmpty
                  ? EmptyState(
                      icon: Icons.school_outlined,
                      title: _all.isEmpty ? Loc.t('No students yet', 'ابھی کوئی طالب علم نہیں') : Loc.t('Nothing found', 'کچھ نہیں ملا'),
                      subtitle: _all.isEmpty ? Loc.t('Tap "New admission" to add the first student', '"نیا داخلہ" دبا کر پہلا طالب علم شامل کریں') : null,
                    )
                  : DeskListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                      itemCount: list.length,
                      gap: 6,
                      itemBuilder: (context, i) => PCard(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: StudentTile(
                          s: list[i],
                          onTap: () => push(context, StudentProfileScreen(studentId: list[i].student.id)),
                        ),
                      ),
                    ),
        ),
      ]),
    );
  }
}
