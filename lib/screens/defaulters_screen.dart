import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/csv_io.dart';
import '../services/messaging.dart';
import '../services/pdf_service.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';
import 'student_profile_screen.dart';

/// Baqaya wale students: class-wise, WhatsApp reminder, list print.
class DefaultersScreen extends StatefulWidget {
  const DefaultersScreen({super.key});

  @override
  State<DefaultersScreen> createState() => _DefaultersScreenState();
}

class _DefaultersScreenState extends State<DefaultersScreen> with AutoRefresh {
  List<Defaulter> _list = [];
  List<SchoolClass> _classes = [];
  String? _classId;
  int _minMonths = 0; // 0 = sab, 2 = 2+ mahine
  bool _includeLeft = false;
  bool _loading = true;
  final Set<String> _sent = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final c = await ClassRepo.all();
    final l = await ReportRepo.defaulters(classId: _classId, includeLeft: _includeLeft);
    if (!mounted) return;
    setState(() {
      _classes = c;
      _list = l;
      _loading = false;
    });
  }

  List<Defaulter> get _shown => _minMonths <= 0 ? _list : _list.where((d) => d.months.length >= _minMonths).toList();

  Future<void> _pdf({bool share = false}) async {
    final l = _shown;
    if (l.isEmpty) return;
    final cls = _classes.where((c) => c.id == _classId).firstOrNull;
    final title = cls == null ? 'Fee Defaulters' : 'Fee Defaulters — ${cls.label}';
    try {
      final b = await PdfService.defaulters(l, title: title);
      if (share) {
        await PdfService.sharePdf(b, 'Defaulters-${Fmt.todayYmd()}.pdf');
      } else {
        await PdfService.printPdf(b, title);
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    final total = list.fold<double>(0, (a, d) => a + d.s.dues);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(
        Loc.t('Defaulters', 'نادہندگان'),
        subtitle: Loc.t('${list.length} students · ${Fmt.money(total)}', '${list.length} طلبہ · ${Fmt.money(total)}'),
        actions: [
          IconButton(tooltip: Loc.t('Print list', 'فہرست پرنٹ'), onPressed: list.isEmpty ? null : _pdf, icon: Icon(Icons.print_outlined, color: pal.gold)),
          IconButton(
              tooltip: Loc.t('Excel (CSV)', 'ایکسل (CSV)'),
              onPressed: list.isEmpty
                  ? null
                  : () async {
                      final m = await CsvExports.defaulters(list);
                      if (context.mounted) toast(context, m);
                    },
              icon: Icon(Icons.table_view_outlined, color: pal.gold)),
          IconButton(
              tooltip: Loc.t('Share PDF', 'پی ڈی ایف بھیجیں'),
              onPressed: list.isEmpty ? null : () => _pdf(share: true),
              icon: Icon(Icons.share_outlined, color: pal.gold)),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Row(children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                key: ValueKey('d-${_classes.length}-$_classId'),
                initialValue: _classes.any((c) => c.id == _classId) ? _classId : null,
                isExpanded: true,
                dropdownColor: pal.card,
                decoration: ThemeManager.field(Loc.t('Class', 'کلاس'), icon: Icons.class_outlined),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(Loc.t('All classes', 'سب کلاسیں'))),
                  for (final c in _classes) DropdownMenuItem<String?>(value: c.id, child: Text(c.label)),
                ],
                onChanged: (v) {
                  _classId = v;
                  _load();
                },
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: ChoiceChips<int>(
            options: [
              (0, Loc.t('All dues', 'سب بقایا')),
              (2, Loc.t('2+ months', '2+ مہینے')),
              (3, Loc.t('3+ months', '3+ مہینے')),
            ],
            value: _minMonths,
            onChanged: (v) => setState(() => _minMonths = v),
          ),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          value: _includeLeft,
          onChanged: (v) {
            _includeLeft = v;
            _load();
          },
          title: Text(Loc.t('Include students who left', 'چھوڑ جانے والے بھی'), style: TextStyle(color: pal.ink, fontSize: 13.5)),
        ),
        Expanded(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: pal.gold))
              : list.isEmpty
                  ? EmptyState(icon: Icons.verified_outlined, title: Loc.t('No defaulters 🎉', 'کوئی نادہندہ نہیں 🎉'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final d = list[i];
                        final st = d.s.student;
                        final hasPhone = st.phone.isNotEmpty || st.phone2.isNotEmpty;
                        return PCard(
                          padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                          onTap: () => push(context, StudentProfileScreen(studentId: st.id)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            StudentTile(s: d.s),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(children: [
                                Expanded(
                                  child: Text(
                                    d.months.isEmpty ? '' : d.months.join(', '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: d.months.length >= 3 ? pal.red : pal.amber, fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (hasPhone) ...[
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: Loc.t('Call', 'کال'),
                                    onPressed: () => Messaging.call(context, st.phone.isNotEmpty ? st.phone : st.phone2),
                                    icon: Icon(Icons.call_outlined, color: pal.gold, size: 20),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: Loc.t('WhatsApp reminder', 'واٹس ایپ یاد دہانی'),
                                    onPressed: () async {
                                      await sendDuesReminder(context, d.s, months: d.months);
                                      if (mounted) setState(() => _sent.add(st.id));
                                    },
                                    icon: Icon(_sent.contains(st.id) ? Icons.mark_chat_read : Icons.chat_outlined,
                                        color: _sent.contains(st.id) ? pal.green : pal.gold, size: 20),
                                  ),
                                ],
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: Loc.t('Receive fee', 'فیس وصول'),
                                  onPressed: () => showReceiveFeeSheet(context, d.s),
                                  icon: Icon(Icons.payments_outlined, color: pal.green, size: 20),
                                ),
                              ]),
                            ),
                          ]),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}
