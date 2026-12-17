import 'package:flutter/material.dart';

import '../services/csv_io.dart';
import '../utils/loc.dart';
import '../widgets/ui.dart';

/// Excel / CSV se students (aur purana baqaya) aik saath.
class ImportStudentsScreen extends StatefulWidget {
  const ImportStudentsScreen({super.key});

  @override
  State<ImportStudentsScreen> createState() => _ImportStudentsScreenState();
}

class _ImportStudentsScreenState extends State<ImportStudentsScreen> {
  ImportPlan? _plan;
  String? _error;
  bool _busy = false;

  Future<void> _template() async {
    try {
      final m = await Csv.save('hanna-school-students-template.csv', StudentImport.template());
      if (mounted) toast(context, m);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final rows = await Csv.pick();
      if (rows == null) {
        setState(() => _busy = false);
        return;
      }
      final plan = await StudentImport.plan(rows);
      if (mounted) {
        setState(() {
          _plan = plan;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ArgumentError ? '${e.message}' : '$e';
        });
      }
    }
  }

  Future<void> _run() async {
    final plan = _plan;
    if (plan == null) return;
    final ok = await confirm(
      context,
      Loc.t('Import ${plan.okCount} students?', '${plan.okCount} طلبہ شامل کریں؟'),
      plan.newClasses.isEmpty
          ? Loc.t('Lines with errors will be skipped.', 'غلطی والی لائنیں چھوڑ دی جائیں گی۔')
          : Loc.t('New classes will be made (fee 0 — set it later): ${plan.newClasses.join(', ')}',
              'نئی کلاسیں بنیں گی (فیس 0 — بعد میں لکھیں): ${plan.newClasses.join('، ')}'),
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final n = await StudentImport.run(plan);
      if (!mounted) return;
      toast(context, Loc.t('$n students imported ✓', '$n طلبہ شامل ✓'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ArgumentError ? '${e.message}' : '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final warnings = plan == null ? 0 : plan.rows.fold<int>(0, (a, r) => a + r.warnings.length);
    final dues = plan == null ? 0.0 : plan.rows.where((r) => r.ok).fold<double>(0, (a, r) => a + r.previousDues);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(Loc.t('Import students', 'طلبہ امپورٹ کریں')),
      bottomNavigationBar: plan != null && plan.okCount > 0
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: GoldButton(
                  label: Loc.t('Import ${plan.okCount} students', '${plan.okCount} طلبہ شامل کریں'),
                  icon: Icons.download_done,
                  busy: _busy,
                  onPressed: _run,
                ),
              ),
            )
          : null,
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        PCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Loc.t('How it works', 'طریقہ'), style: TextStyle(color: pal.gold, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              Loc.t(
                  '1. Download the template and open it in Excel.\n'
                      '2. Fill one student per row (name and class are required; class must match e.g. "Class 5", section "A").\n'
                      '3. "previous_dues" = old balance from your register.\n'
                      '4. Save as "CSV UTF-8" and choose the file here.',
                  '1. ٹیمپلیٹ ڈاؤن لوڈ کر کے ایکسل میں کھولیں۔\n'
                      '2. ہر لائن میں ایک طالب علم (نام اور کلاس ضروری؛ مثلاً "Class 5"، سیکشن "A")۔\n'
                      '3. "previous_dues" = رجسٹر کا پرانا بقایا۔\n'
                      '4. "CSV UTF-8" میں محفوظ کر کے یہاں فائل چنیں۔'),
              style: TextStyle(color: pal.ink, height: 1.5),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), side: BorderSide(color: pal.gold)),
              onPressed: _template,
              icon: Icon(Icons.table_view_outlined, color: pal.gold),
              label: Text(Loc.t('Template', 'ٹیمپلیٹ'), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GoldButton(label: Loc.t('Choose CSV', 'فائل چنیں'), icon: Icons.upload_file, busy: _busy && plan == null, onPressed: _pick),
          ),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: pal.red))),
        if (plan != null) ...[
          const SizedBox(height: 14),
          PCard(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(Loc.t('${plan.rows.length} rows', '${plan.rows.length} لائنیں'), color: pal.ink, soft: pal.cardAlt),
              Pill(Loc.t('${plan.okCount} OK', '${plan.okCount} درست'), color: pal.green, soft: pal.greenSoft),
              if (plan.errorCount > 0) Pill(Loc.t('${plan.errorCount} errors', '${plan.errorCount} غلط'), color: pal.red, soft: pal.redSoft),
              if (warnings > 0) Pill(Loc.t('$warnings warnings', '$warnings انتباہ'), color: pal.amber, soft: pal.amberSoft),
              if (dues > 0) Pill(Loc.t('Old dues ${dues.toStringAsFixed(0)}', 'پرانا بقایا ${dues.toStringAsFixed(0)}'), color: pal.gold, soft: pal.goldSoft),
            ]),
          ),
          if (plan.newClasses.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(Loc.t('New classes: ${plan.newClasses.join(', ')}', 'نئی کلاسیں: ${plan.newClasses.join('، ')}'),
                  style: TextStyle(color: pal.amber, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 8),
          for (final r in plan.rows.where((r) => !r.ok || r.warnings.isNotEmpty).take(80))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${Loc.t('Line', 'لائن')} ${r.line}: ${r.student.name.isEmpty ? '-' : r.student.name}',
                      style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                  for (final e in r.errors) Text('✗ $e', style: TextStyle(color: pal.red, fontSize: 12.5)),
                  for (final w in r.warnings) Text('! $w', style: TextStyle(color: pal.amber, fontSize: 12.5)),
                ]),
              ),
            ),
          if (plan.okCount > 0) ...[
            SectionTitle(Loc.t('Preview', 'جھلک')),
            for (final r in plan.rows.where((r) => r.ok).take(30))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(r.student.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
                subtitle: Text('${r.student.code} · ${r.classLabel}${r.student.fatherName.isEmpty ? '' : ' · ${r.student.fatherName}'}',
                    style: TextStyle(color: pal.muted, fontSize: 12)),
                trailing: r.previousDues > 0 ? Text(r.previousDues.toStringAsFixed(0), style: TextStyle(color: pal.red, fontWeight: FontWeight.w800)) : null,
              ),
          ],
        ],
      ]),
    );
  }
}
