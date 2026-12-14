import 'package:flutter/material.dart';

import '../db/school_repo.dart';
import '../models/models.dart';
import '../services/perm.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/refresh.dart';
import '../widgets/ui.dart';

/// Classes / sections aur un ki monthly fee.
class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key});

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> with AutoRefresh {
  List<SchoolClass> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onDataChanged() => _load();

  Future<void> _load() async {
    final l = await ClassRepo.all();
    if (mounted) {
      setState(() {
        _list = l;
        _loading = false;
      });
    }
  }

  Future<void> _edit([SchoolClass? c]) async {
    final name = TextEditingController(text: c?.name ?? '');
    final section = TextEditingController(text: c?.section ?? '');
    final fee = TextEditingController(text: c == null || c.monthlyFee == 0 ? '' : c.monthlyFee.toStringAsFixed(0));
    final adm = TextEditingController(text: c == null || c.admissionFee == 0 ? '' : c.admissionFee.toStringAsFixed(0));
    final sort = TextEditingController(text: '${c?.sort ?? _list.length}');
    var active = c?.active ?? true;
    String? error;
    await showGymSheet<void>(
      context,
      title: c == null ? Loc.t('New class', 'نئی کلاس') : Loc.t('Edit class', 'کلاس میں تبدیلی'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, decoration: ThemeManager.field(Loc.t('Class name (e.g. Class 5)', 'کلاس کا نام (مثلاً Class 5)'), icon: Icons.class_outlined)),
          const SizedBox(height: 10),
          TextField(controller: section, decoration: ThemeManager.field(Loc.t('Section (optional: A, B, Blue…)', 'سیکشن (اختیاری)'), icon: Icons.segment)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: fee,
                keyboardType: TextInputType.number,
                decoration: ThemeManager.field(Loc.t('Monthly fee', 'ماہانہ فیس'), icon: Icons.payments_outlined, prefixText: '${Fmt.currency} '),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: adm,
                keyboardType: TextInputType.number,
                decoration: ThemeManager.field(Loc.t('Admission fee', 'داخلہ فیس'), icon: Icons.how_to_reg_outlined, prefixText: '${Fmt.currency} '),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: sort,
            keyboardType: TextInputType.number,
            decoration: ThemeManager.field(Loc.t('Order in list', 'فہرست میں ترتیب'), icon: Icons.sort),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: active,
            onChanged: (v) => setS(() => active = v),
            title: Text(Loc.t('Active', 'فعال'), style: TextStyle(color: pal.ink)),
          ),
          if (c != null && c.studentCount > 0)
            Text(
              Loc.t('New fee applies from the next monthly challan. Old challans stay the same.',
                  'نئی فیس اگلے ماہانہ چالان سے لگے گی۔ پرانے چالان ویسے ہی رہیں گے۔'),
              style: TextStyle(color: pal.muted, fontSize: 12),
            ),
          if (error != null) Text(error!, style: TextStyle(color: pal.red)),
          const SizedBox(height: 12),
          GoldButton(
            label: Loc.t('Save', 'محفوظ کریں'),
            onPressed: () async {
              final x = SchoolClass(
                id: c?.id ?? '',
                name: name.text.trim(),
                section: section.text.trim(),
                monthlyFee: Fmt.toDouble(fee.text),
                admissionFee: Fmt.toDouble(adm.text),
                sort: Fmt.toInt(sort.text),
                active: active,
              );
              try {
                if (c == null) {
                  await ClassRepo.create(x);
                } else {
                  await ClassRepo.save(x);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                setS(() => error = e is ArgumentError ? '${e.message}' : '$e');
              }
            },
          ),
          if (c != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                final ok = await confirm(ctx, Loc.t('Delete class?', 'کلاس مٹائیں؟'), c.label, danger: true, yes: Loc.t('Delete', 'مٹائیں'));
                if (!ok) return;
                try {
                  await ClassRepo.delete(c.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  setS(() => error = e is ArgumentError ? '${e.message}' : '$e');
                }
              },
              icon: Icon(Icons.delete_outline, color: pal.red),
              label: Text(Loc.t('Delete class', 'کلاس مٹائیں'), style: TextStyle(color: pal.red)),
            ),
          ],
        ]),
      ),
    );
  }

  /// Naya saal: ek class ke sab bachche agli class mein (ya "Passed out").
  Future<void> _promote() async {
    String? from;
    String? to = '';
    String? error;
    var busy = false;
    await showGymSheet<void>(
      context,
      title: Loc.t('Promote students (new session)', 'طلبہ اگلی کلاس میں (نیا سیشن)'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            Loc.t('Tip: start from the highest class (Class 10 → Passed out), then 9 → 10, and so on — so classes don\'t mix.',
                'مشورہ: سب سے اوپر والی کلاس سے شروع کریں (10 ← فارغ)، پھر 9 ← 10 وغیرہ — تاکہ کلاسیں آپس میں نہ ملیں۔'),
            style: TextStyle(color: pal.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: from,
            isExpanded: true,
            dropdownColor: pal.card,
            decoration: ThemeManager.field(Loc.t('From class', 'اس کلاس سے'), icon: Icons.logout),
            items: [
              for (final c in _list.where((c) => c.studentCount > 0))
                DropdownMenuItem(value: c.id, child: Text('${c.label} (${c.studentCount})')),
            ],
            onChanged: (v) => setS(() => from = v),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: to,
            isExpanded: true,
            dropdownColor: pal.card,
            decoration: ThemeManager.field(Loc.t('To class', 'اس کلاس میں'), icon: Icons.login),
            items: [
              DropdownMenuItem(value: '', child: Text(Loc.t('Passed out (leave school)', 'فارغ (اسکول ختم)'))),
              for (final c in _list.where((c) => c.active)) DropdownMenuItem(value: c.id, child: Text(c.label)),
            ],
            onChanged: (v) => setS(() => to = v),
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error!, style: TextStyle(color: pal.red)),
          ],
          const SizedBox(height: 14),
          GoldButton(
            label: Loc.t('Promote', 'اگلی کلاس میں بھیجیں'),
            icon: Icons.upgrade,
            busy: busy,
            onPressed: () async {
              if (from == null || from == to) {
                setS(() => error = Loc.t('Choose two different classes', 'دو الگ کلاسیں منتخب کریں'));
                return;
              }
              setS(() => busy = true);
              try {
                final n = await ClassRepo.promote(from!, (to ?? '').isEmpty ? null : to);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) toast(context, Loc.t('$n students moved', '$n طلبہ منتقل'));
              } catch (e) {
                setS(() {
                  busy = false;
                  error = '$e';
                });
              }
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = Perm.canEditFees;
    final students = _list.fold<int>(0, (a, c) => a + c.studentCount);
    final monthly = _list.fold<double>(0, (a, c) => a + c.monthlyFee * c.studentCount);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Classes & fees', 'کلاسیں اور فیس'),
          subtitle: Loc.t('$students students · approx. ${Fmt.money(monthly)} / month', '$students طلبہ · تقریباً ${Fmt.money(monthly)} ماہانہ'),
          actions: [
            if (canEdit)
              IconButton(tooltip: Loc.t('Promote students', 'اگلی کلاس'), onPressed: _promote, icon: Icon(Icons.upgrade, color: pal.gold)),
          ]),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              backgroundColor: pal.gold,
              foregroundColor: pal.onGold,
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(Loc.t('Class', 'کلاس')),
            )
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: pal.gold))
          : _list.isEmpty
              ? EmptyState(icon: Icons.class_outlined, title: Loc.t('No classes yet', 'ابھی کوئی کلاس نہیں'))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                  for (final c in _list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PCard(
                        onTap: canEdit ? () => _edit(c) : null,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(children: [
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: c.active ? pal.goldSoft : pal.cardAlt, borderRadius: BorderRadius.circular(12)),
                            child: Text('${c.studentCount}', style: TextStyle(color: c.active ? pal.gold : pal.muted, fontWeight: FontWeight.w900)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(c.label, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w800)),
                              Text(
                                [
                                  Loc.t('${c.studentCount} students', '${c.studentCount} طلبہ'),
                                  if (c.admissionFee > 0) Loc.t('Admission ${Fmt.money(c.admissionFee)}', 'داخلہ ${Fmt.money(c.admissionFee)}'),
                                  if (!c.active) Loc.t('Inactive', 'غیر فعال'),
                                ].join(' · '),
                                style: TextStyle(color: pal.muted, fontSize: 12),
                              ),
                            ]),
                          ),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(Fmt.money(c.monthlyFee),
                                style: TextStyle(color: c.monthlyFee > 0 ? pal.ink : pal.red, fontWeight: FontWeight.w900)),
                            Text(Loc.t('per month', 'ماہانہ'), style: TextStyle(color: pal.muted, fontSize: 11)),
                          ]),
                        ]),
                      ),
                    ),
                ]),
    );
  }
}
