import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../db/school_more_repo.dart';
import '../db/school_repo.dart';
import '../models/models.dart';
import '../models/school_models.dart';
import '../services/perm.dart';
import '../services/photo_service.dart';
import '../theme/theme_manager.dart';
import '../utils/fmt.dart';
import '../utils/loc.dart';
import '../widgets/contact_pick_button.dart';
import '../widgets/ui.dart';
import 'fee_sheets.dart';
import 'student_profile_screen.dart';

/// Naya daakhla / student ki tafseel badlo.
class StudentFormScreen extends StatefulWidget {
  final Student? student;
  final String? classId;
  /// Admission enquiry se daakhla: naam / walid / phone pehle se bhare.
  final Enquiry? enquiry;
  const StudentFormScreen({super.key, this.student, this.classId, this.enquiry});

  @override
  State<StudentFormScreen> createState() => _StudentFormScreenState();
}

class _StudentFormScreenState extends State<StudentFormScreen> {
  final _name = TextEditingController();
  final _father = TextEditingController();
  final _code = TextEditingController();
  final _roll = TextEditingController();
  final _phone = TextEditingController();
  final _phone2 = TextEditingController();
  final _bForm = TextEditingController();
  final _address = TextEditingController();
  final _concession = TextEditingController();
  final _transport = TextEditingController();
  final _family = TextEditingController();
  final _notes = TextEditingController();
  final _admFee = TextEditingController();
  final _opening = TextEditingController();
  final _paidNow = TextEditingController();

  String _gender = 'male';
  String? _classId;
  DateTime _admission = Fmt.today();
  DateTime? _dob;
  String? _photoB64;
  bool _photoRemoved = false;
  bool _busy = false;
  String _method = 'Cash';
  List<SchoolClass> _classes = [];
  List<StudentSummary> _siblings = [];

  bool get _editing => widget.student != null;

  @override
  void initState() {
    super.initState();
    final s = widget.student;
    if (s != null) {
      _name.text = s.name;
      _father.text = s.fatherName;
      _code.text = s.code;
      _roll.text = s.rollNo;
      _phone.text = s.phone;
      _phone2.text = s.phone2;
      _bForm.text = s.bForm;
      _address.text = s.address;
      _concession.text = s.concession > 0 ? s.concession.toStringAsFixed(0) : '';
      _transport.text = s.transportFee > 0 ? s.transportFee.toStringAsFixed(0) : '';
      _family.text = s.familyCode;
      _notes.text = s.notes;
      _gender = s.gender.isEmpty ? 'male' : s.gender;
      _classId = s.classId;
      _admission = Fmt.parseYmd(s.admissionDate) ?? Fmt.today();
      _dob = Fmt.parseYmd(s.dob);
    } else {
      _classId = widget.classId;
      final e = widget.enquiry;
      if (e != null) {
        _name.text = e.name;
        _father.text = e.fatherName;
        _phone.text = e.phone;
        _notes.text = e.notes;
      }
      StudentRepo.nextCode().then((c) {
        if (mounted && _code.text.isEmpty) setState(() => _code.text = c);
      });
    }
    ClassRepo.all(activeOnly: true).then((l) {
      if (!mounted) return;
      setState(() {
        _classes = l;
        if (_classId != null && !l.any((c) => c.id == _classId)) {
          // Band class ka student: phir bhi dikhe.
          ClassRepo.get(_classId!).then((c) {
            if (c != null && mounted) setState(() => _classes = [..._classes, c]);
          });
        }
        if (!_editing) _applyClassFee();
      });
    });
  }

  SchoolClass? get _class => _classes.where((c) => c.id == _classId).firstOrNull;

  void _applyClassFee() {
    final c = _class;
    if (c != null && !_editing) _admFee.text = c.admissionFee > 0 ? c.admissionFee.toStringAsFixed(0) : '';
  }

  @override
  void dispose() {
    for (final c in [
      _name, _father, _code, _roll, _phone, _phone2, _bForm, _address, _concession, _transport, _family, _notes, _admFee,
      _opening, _paidNow,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _mobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> _pickPhoto() async {
    final source = !_mobile
        ? ImageSource.gallery
        : await showModalBottomSheet<ImageSource>(
            context: context,
            backgroundColor: pal.card,
            builder: (ctx) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  leading: Icon(Icons.photo_camera, color: pal.gold),
                  title: Text(Loc.t('Camera', 'کیمرہ')),
                  onTap: () => Navigator.pop(ctx, ImageSource.camera),
                ),
                ListTile(
                  leading: Icon(Icons.photo_library, color: pal.gold),
                  title: Text(Loc.t('Gallery', 'گیلری')),
                  onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                ),
              ]),
            ),
          );
    if (source == null) return;
    final b64 = await PhotoService.pick(source);
    if (b64 != null && mounted) {
      setState(() {
        _photoB64 = b64;
        _photoRemoved = false;
      });
    }
  }

  Future<void> _findSiblings() async {
    final f = _family.text.trim();
    final l = f.isEmpty ? <StudentSummary>[] : await StudentRepo.siblings(f, exceptId: widget.student?.id);
    if (mounted) setState(() => _siblings = l);
  }

  /// Walid ke phone se family code (bhai behan khud jur jayein).
  Future<void> _familyFromPhone() async {
    final ph = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (ph.length < 7) {
      toast(context, Loc.t('Enter father\'s phone first', 'پہلے والد کا فون لکھیں'));
      return;
    }
    _family.text = 'F-${ph.substring(ph.length - 7)}';
    await _findSiblings();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      toast(context, Loc.t('Enter student name', 'طالب علم کا نام لکھیں'));
      return;
    }
    if (_classId == null) {
      toast(context, Loc.t('Choose a class', 'کلاس منتخب کریں'));
      return;
    }
    setState(() => _busy = true);
    final s = Student(
      id: widget.student?.id ?? '',
      code: _code.text.trim(),
      name: _name.text.trim(),
      rollNo: _roll.text.trim(),
      fatherName: _father.text.trim(),
      phone: _phone.text.trim(),
      phone2: _phone2.text.trim(),
      gender: _gender,
      dob: _dob == null ? null : Fmt.ymd(_dob!),
      bForm: _bForm.text.trim(),
      address: _address.text.trim(),
      classId: _classId,
      admissionDate: Fmt.ymd(_admission),
      concession: Fmt.toDouble(_concession.text),
      transportFee: Fmt.toDouble(_transport.text),
      familyCode: _family.text.trim(),
      notes: _notes.text.trim(),
      status: widget.student?.status ?? 'active',
      leftOn: widget.student?.leftOn,
    );
    try {
      if (_editing) {
        await StudentRepo.save(s);
        if (_photoB64 != null || _photoRemoved) {
          await StudentRepo.setPhoto(s.id, _photoRemoved ? null : _photoB64);
          PhotoService.invalidate(s.id);
        }
        if (mounted) Navigator.pop(context, true);
        return;
      }
      final id = await StudentRepo.create(
        s,
        photo: _photoB64,
        admissionCharge: Fmt.toDouble(_admFee.text),
        openingDues: Fmt.toDouble(_opening.text),
      );
      final enq = widget.enquiry;
      if (enq != null) await EnquiryRepo.setStatus(enq.id, 'admitted', studentId: id);
      final paid = Fmt.toDouble(_paidNow.text);
      if (paid > 0) {
        final p = await PaymentRepo.create(studentId: id, amount: paid, method: _method, note: 'Admission');
        if (mounted) await showReceiptActions(context, p, forMonths: 'Admission');
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => StudentProfileScreen(studentId: id)));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e is ArgumentError ? '${e.message}' : '$e');
      }
    }
  }

  Widget _photo() {
    Widget inner;
    if (_photoB64 != null) {
      inner = ClipOval(child: Image.memory(base64Decode(_photoB64!), width: 96, height: 96, fit: BoxFit.cover));
    } else if (_editing && !_photoRemoved && widget.student!.hasPhoto) {
      inner = MemberAvatar(memberId: widget.student!.id, name: widget.student!.name, hasPhoto: true, size: 96);
    } else {
      inner = Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(shape: BoxShape.circle, color: pal.goldSoft),
        child: Icon(Icons.school, size: 46, color: pal.gold),
      );
    }
    return Center(
      child: Stack(children: [
        GestureDetector(onTap: _pickPhoto, child: inner),
        Positioned(
          right: 0,
          bottom: 0,
          child: Material(
            color: pal.gold,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _pickPhoto,
              child: Padding(padding: const EdgeInsets.all(7), child: Icon(Icons.photo_camera, size: 17, color: pal.onGold)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _gap() => const SizedBox(height: 12);

  Widget _field(TextEditingController c, String label, IconData icon,
          {TextInputType? type, Widget? suffix, String? prefix, bool enabled = true, int lines = 1, ValueChanged<String>? onChanged}) =>
      TextField(
        controller: c,
        enabled: enabled,
        keyboardType: type,
        maxLines: lines,
        onChanged: onChanged,
        textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
        decoration: ThemeManager.field(label, icon: icon, suffix: suffix, prefixText: prefix),
      );

  @override
  Widget build(BuildContext context) {
    final cls = _class;
    final canFee = Perm.canEditFees || !_editing;
    final monthly = (cls?.monthlyFee ?? 0) - Fmt.toDouble(_concession.text) + Fmt.toDouble(_transport.text);
    final charges = Fmt.toDouble(_admFee.text) + Fmt.toDouble(_opening.text);
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: gymAppBar(_editing ? Loc.t('Edit student', 'طالب علم میں تبدیلی') : Loc.t('New admission', 'نیا داخلہ')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            _photo(),
            if (_editing && (_photoB64 != null || (!_photoRemoved && widget.student!.hasPhoto)))
              Center(
                child: TextButton(
                  onPressed: () => setState(() {
                    _photoB64 = null;
                    _photoRemoved = true;
                  }),
                  child: Text(Loc.t('Remove photo', 'تصویر ہٹائیں'), style: TextStyle(color: pal.red)),
                ),
              ),
            SectionTitle(Loc.t('Student', 'طالب علم')),
            _field(_name, Loc.t('Student name *', 'طالب علم کا نام *'), Icons.person_outline),
            _gap(),
            _field(_father, Loc.t('Father / guardian name', 'والد / سرپرست کا نام'), Icons.person_outline),
            _gap(),
            ChoiceChips<String>(
              options: [('male', Loc.t('Boy', 'لڑکا')), ('female', Loc.t('Girl', 'لڑکی'))],
              value: _gender,
              onChanged: (v) => setState(() => _gender = v),
            ),
            _gap(),
            DropdownButtonFormField<String>(
              key: ValueKey('cls-${_classes.length}'),
              initialValue: _classes.any((c) => c.id == _classId) ? _classId : null,
              isExpanded: true,
              dropdownColor: pal.card,
              decoration: ThemeManager.field(Loc.t('Class *', 'کلاس *'), icon: Icons.class_outlined),
              items: [
                for (final c in _classes)
                  DropdownMenuItem(value: c.id, child: Text('${c.label}  ·  ${Fmt.money(c.monthlyFee)}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() {
                _classId = v;
                _applyClassFee();
              }),
            ),
            _gap(),
            Row(children: [
              Expanded(child: _field(_code, Loc.t('Admission no', 'داخلہ نمبر'), Icons.badge_outlined, type: TextInputType.text)),
              const SizedBox(width: 10),
              Expanded(child: _field(_roll, Loc.t('Roll no', 'رول نمبر'), Icons.numbers, type: TextInputType.number)),
            ]),
            _gap(),
            DateField(label: Loc.t('Admission date', 'تاریخ داخلہ'), value: _admission, onChanged: (d) => setState(() => _admission = d)),
            _gap(),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _dob ?? DateTime(DateTime.now().year - 8),
                  firstDate: DateTime(1990),
                  lastDate: DateTime.now(),
                );
                if (d != null) setState(() => _dob = DateTime.utc(d.year, d.month, d.day));
              },
              child: InputDecorator(
                decoration: ThemeManager.field(Loc.t('Date of birth', 'تاریخ پیدائش'), icon: Icons.cake_outlined),
                child: Text(_dob == null ? '-' : Fmt.dateOf(_dob!), style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600)),
              ),
            ),
            _gap(),
            _field(_bForm, Loc.t('B-Form / CNIC', 'بی فارم / شناختی کارڈ'), Icons.credit_card, type: TextInputType.number),
            SectionTitle(Loc.t('Contact', 'رابطہ')),
            _field(_phone, Loc.t('Father phone (WhatsApp)', 'والد کا فون (واٹس ایپ)'), Icons.phone_outlined,
                type: TextInputType.phone, suffix: ContactPickButton(phone: _phone, name: _father)),
            _gap(),
            _field(_phone2, Loc.t('Other phone', 'دوسرا فون'), Icons.phone_android, type: TextInputType.phone,
                suffix: ContactPickButton(phone: _phone2)),
            _gap(),
            _field(_address, Loc.t('Address', 'پتہ'), Icons.place_outlined, lines: 2),
            SectionTitle(Loc.t('Monthly fee', 'ماہانہ فیس')),
            if (cls != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(Loc.t('Class fee: ${Fmt.money(cls.monthlyFee)}', 'کلاس فیس: ${Fmt.money(cls.monthlyFee)}'),
                    style: TextStyle(color: pal.muted)),
              ),
            Row(children: [
              Expanded(
                child: _field(_concession, Loc.t('Concession / month', 'ماہانہ رعایت'), Icons.discount_outlined,
                    type: TextInputType.number, enabled: canFee, prefix: '${Fmt.currency} ', onChanged: (_) => setState(() {})),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(_transport, Loc.t('Transport / month', 'ٹرانسپورٹ ماہانہ'), Icons.directions_bus_outlined,
                    type: TextInputType.number, enabled: canFee, prefix: '${Fmt.currency} ', onChanged: (_) => setState(() {})),
              ),
            ]),
            if (cls != null) ...[
              const SizedBox(height: 8),
              Text(Loc.t('Monthly payable: ${Fmt.money(monthly < 0 ? 0 : monthly)}', 'ماہانہ قابل ادا: ${Fmt.money(monthly < 0 ? 0 : monthly)}'),
                  style: TextStyle(color: pal.gold, fontWeight: FontWeight.w800)),
            ],
            _gap(),
            _field(_family, Loc.t('Family code (siblings)', 'فیملی کوڈ (بہن بھائی)'), Icons.family_restroom,
                type: TextInputType.text,
                onChanged: (_) => _findSiblings(),
                suffix: IconButton(
                  tooltip: Loc.t('From father\'s phone', 'والد کے فون سے'),
                  icon: Icon(Icons.auto_fix_high, color: pal.gold),
                  onPressed: _familyFromPhone,
                )),
            if (_siblings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  Loc.t('Siblings: ${_siblings.map((e) => '${e.student.name} (${e.className})').join(', ')}',
                      'بہن بھائی: ${_siblings.map((e) => '${e.student.name} (${e.className})').join('، ')}'),
                  style: TextStyle(color: pal.green, fontSize: 12.5),
                ),
              ),
            if (!_editing) ...[
              SectionTitle(Loc.t('Admission charges', 'داخلہ کے چارجز')),
              Row(children: [
                Expanded(
                  child: _field(_admFee, Loc.t('Admission fee', 'داخلہ فیس'), Icons.how_to_reg_outlined,
                      type: TextInputType.number, prefix: '${Fmt.currency} ', onChanged: (_) => setState(() {})),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(_opening, Loc.t('Previous dues', 'پچھلا بقایا'), Icons.history,
                      type: TextInputType.number, prefix: '${Fmt.currency} ', onChanged: (_) => setState(() {})),
                ),
              ]),
              _gap(),
              _field(_paidNow, Loc.t('Received now', 'ابھی وصول'), Icons.payments_outlined,
                  type: TextInputType.number, prefix: '${Fmt.currency} ', onChanged: (_) => setState(() {})),
              if (Fmt.toDouble(_paidNow.text) > 0) ...[
                _gap(),
                ChoiceChips<String>(
                  options: [for (final m in paymentMethods) (m, m)],
                  value: _method,
                  onChanged: (v) => setState(() => _method = v),
                ),
              ],
              if (charges > 0) ...[
                const SizedBox(height: 8),
                Text(
                  Loc.t('Charges ${Fmt.money(charges)} · balance after: ${Fmt.money(charges - Fmt.toDouble(_paidNow.text))}',
                      'چارجز ${Fmt.money(charges)} · بقایا: ${Fmt.money(charges - Fmt.toDouble(_paidNow.text))}'),
                  style: TextStyle(color: pal.muted),
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  Loc.t('Monthly fee challans are made from Fees → Monthly challans.',
                      'ماہانہ فیس کے چالان فیس ← ماہانہ چالان سے بنتے ہیں۔'),
                  style: TextStyle(color: pal.muted, fontSize: 12),
                ),
              ),
            ],
            _gap(),
            _field(_notes, Loc.t('Notes', 'نوٹس'), Icons.notes, lines: 2),
            const SizedBox(height: 20),
            GoldButton(
              label: _editing ? Loc.t('Save changes', 'تبدیلی محفوظ کریں') : Loc.t('Save admission', 'داخلہ محفوظ کریں'),
              icon: Icons.check_circle,
              busy: _busy,
              onPressed: _save,
            ),
          ]),
        ),
      ),
    );
  }
}
