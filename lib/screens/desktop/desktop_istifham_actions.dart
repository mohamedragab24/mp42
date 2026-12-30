// استفهامات سطح المكتب: طرح طلب جديد، وتقديم عرض من المُفهم.
// نفس دوال السيرفر اللي الموبايل بيستخدمها: getSessionPricing / createIstifhamRequest / submitOffer.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/categories_tree.dart';
import '../../desktop/desktop_layout.dart';
import '../../services/auth_state.dart';
import '../../services/desktop_api_service.dart';
import '../../desktop/istifham_restriction.dart';
import '../../services/desktop_actions_service.dart';
import '../../widgets/category_picker.dart';

/// جدول أسعار الجلسات كما يرجعه السيرفر (بدون أي حساب محلي).
class _Pricing {
  _Pricing(this.raw);
  final Map<String, dynamic> raw;

  List<Map<String, dynamic>> get types =>
      (raw['types'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get durations =>
      (raw['durations'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  String get version => (raw['version'] ?? '').toString();

  int? floorFor(String typeId, int minutes) {
    final floors = raw['floors'];
    if (floors is! Map) return null;
    final row = floors[typeId];
    if (row is! Map) return null;
    final v = row['$minutes'];
    return (v is num) ? v.toInt() : null;
  }

  String text(String key, {String fallback = ''}) {
    final texts = raw['texts'];
    if (texts is Map && texts[key] is String) return texts[key] as String;
    return fallback;
  }
}

String _webDateTime(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}';
}

String _fmt(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)} — ${two(d.hour)}:${two(d.minute)}';
}

Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime.now().subtract(const Duration(days: 1)),
    lastDate: DateTime.now().add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

// ============================ طرح طلب جديد ============================

class DesktopNewIstifhamScreen extends StatefulWidget {
  const DesktopNewIstifhamScreen({super.key});

  @override
  State<DesktopNewIstifhamScreen> createState() => _DesktopNewIstifhamScreenState();
}

class _DesktopNewIstifhamScreenState extends State<DesktopNewIstifhamScreen> {
  final _actions = DesktopActionsService.instance;
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _goal = TextEditingController();
  final _price = TextEditingController();

  _Pricing? _pricing;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  CategoryChoice _choice = const CategoryChoice();
  DateTime? _when;
  String _type = '';
  int? _duration;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _goal.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await _actions.call('getSessionPricing');
      final p = _Pricing(raw);
      if (!mounted) return;
      setState(() {
        _pricing = p;
        _type = p.types.isNotEmpty ? (p.types.first['id'] ?? '').toString() : '';
        _duration = p.durations.isNotEmpty ? (p.durations.first['minutes'] as num?)?.toInt() : null;
        _loading = false;
      });
      _syncFloor();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل جدول أسعار الجلسات';
        _loading = false;
      });
    }
  }

  int? get _floor {
    final p = _pricing;
    if (p == null || _type.isEmpty || _duration == null) return null;
    return p.floorFor(_type, _duration!);
  }

  /// السعر يبدأ من أرضية السيرفر ولا يقل عنها (نفس منطق الموبايل).
  void _syncFloor() {
    final floor = _floor;
    if (floor == null) return;
    final current = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (current == null || current < floor) _price.text = '$floor';
    if (mounted) setState(() {});
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _submit() async {
    final p = _pricing;
    if (p == null) {
      _snack('جدول الأسعار لم يتحمل بعد');
      return;
    }
    final floor = _floor;
    if (_type.isEmpty || _duration == null || floor == null) {
      _snack(p.text('chooseBoth', fallback: 'اختر نوع الجلسة ومدتها'));
      return;
    }
    final price = double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (price == null || price <= 0) {
      _snack('السعر غير صحيح');
      return;
    }
    if (price < floor) {
      _snack(p.text('belowFloor', fallback: 'أقل سعر مسموح {price}').replaceAll('{price}', '$floor'));
      return;
    }
    if (_title.text.trim().isEmpty ||
        _desc.text.trim().isEmpty ||
        _goal.text.trim().isEmpty ||
        _choice.isEmpty ||
        (isOtherNode(_choice.main, _choice.sub, _choice.opt) && _choice.custom.isEmpty) ||
        _when == null) {
      _snack('يرجى تعبئة كافة الحقول المطلوبة');
      return;
    }
    setState(() => _saving = true);
    final payload = <String, dynamic>{
      'sessionType': _type,
      'sessionDuration': _duration,
      'sessionFloor': floor,
      'sessionPricing': {
        'type': _type,
        'duration': _duration,
        'floor': floor,
        'price': price,
        'version': p.version,
        'appliedAt': DateTime.now().toIso8601String(),
      },
      'title': _title.text.trim(),
      'description': _desc.text.trim(),
      'goal': _goal.text.trim(),
      ..._choice.toFields(),
      if (_choice.custom.trim().isNotEmpty) 'categoryOther': _choice.custom.trim(),
      'meetingTime': _webDateTime(_when!),
      'originalAmount': price,
      'amount': price,
      'couponApplied': null,
      'status': 'pending_approval',
      'mustafhemId': AuthState.uid.value,
      'mustafhemName': AuthState.displayName.value.isEmpty ? 'مستخدم' : AuthState.displayName.value,
      'createdAt': DateTime.now().toIso8601String(),
    };
    try {
      final r = await _actions.call('createIstifhamRequest', payload);
      final id = (r['requestId'] ?? '').toString().trim();
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('تم الإرسال! هيتم مراجعة طلبك ونشره خلال دقائق');
      if (id.isNotEmpty) {
        context.pushReplacement('/desktop-istifham/$id');
      } else {
        context.pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر إرسال الطلب');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pricing;
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('طرح استفهام جديد'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
            ]),
          );
        }
        return DesktopPage(
          maxWidth: 900,
          child: ListView(children: [
            TextField(
              key: const ValueKey('desktop-istifham-title'),
              controller: _title,
              decoration: const InputDecoration(labelText: 'عنوان الطلب *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _desc,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'وصف المشكلة *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _goal,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'الهدف من الجلسة *', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            const Text('القسم', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            CategoryPicker(value: _choice, onChanged: (v) => setState(() => _choice = v)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const ValueKey('desktop-istifham-type'),
                  value: _type.isEmpty ? null : _type,
                  decoration: InputDecoration(
                    labelText: p?.text('typeTitle', fallback: 'نوع الجلسة') ?? 'نوع الجلسة',
                    border: const OutlineInputBorder(),
                  ),
                  items: (p?.types ?? const [])
                      .map((t) => DropdownMenuItem(
                            value: (t['id'] ?? '').toString(),
                            child: Text((t['label'] ?? t['id'] ?? '').toString()),
                          ))
                      .toList(),
                  onChanged: (v) {
                    setState(() => _type = v ?? '');
                    _syncFloor();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('desktop-istifham-duration'),
                  value: _duration,
                  decoration: InputDecoration(
                    labelText: p?.text('durationTitle', fallback: 'مدة الجلسة') ?? 'مدة الجلسة',
                    border: const OutlineInputBorder(),
                  ),
                  items: (p?.durations ?? const [])
                      .map((d) => DropdownMenuItem(
                            value: (d['minutes'] as num?)?.toInt() ?? 0,
                            child: Text((d['label'] ?? '${d['minutes']}').toString()),
                          ))
                      .toList(),
                  onChanged: (v) {
                    setState(() => _duration = v);
                    _syncFloor();
                  },
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('desktop-istifham-when'),
                  onPressed: () async {
                    final picked = await _pickDateTime(context, _when ?? DateTime.now().add(const Duration(hours: 3)));
                    if (picked != null) setState(() => _when = picked);
                  },
                  icon: const Icon(Icons.event),
                  label: Text(_when == null ? 'موعد الجلسة *' : _fmt(_when!)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _price,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _floor == null ? 'سعرك (ج.م) *' : 'سعرك (ج.م) — أقل سعر ${_floor!}',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            Row(children: [
              FilledButton.icon(
                key: const ValueKey('desktop-istifham-submit'),
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.send),
                label: Text(_saving ? 'جارٍ الإرسال...' : 'إرسال الطلب'),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: () => context.pop(), child: const Text('إلغاء')),
            ]),
          ]),
        );
      }),
    );
  }
}

// ============================ تقديم عرض ============================

class DesktopMakeOfferScreen extends StatefulWidget {
  const DesktopMakeOfferScreen({super.key, required this.requestId, this.requestTitle = ''});

  final String requestId;
  final String requestTitle;

  @override
  State<DesktopMakeOfferScreen> createState() => _DesktopMakeOfferScreenState();
}

class _DesktopMakeOfferScreenState extends State<DesktopMakeOfferScreen> {
  final _actions = DesktopActionsService.instance;
  final _amount = TextEditingController();
  final _details = TextEditingController();

  _Pricing? _pricing;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _type = '';
  int? _duration;
  DateTime? _readyAt;

  /// ج-٦/ج-٩: تقديم العرض مقفول وقت التقييد.
  IstifhamRestriction _restriction = IstifhamRestriction.none;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final raw = await _actions.call('getSessionPricing');
      final p = _Pricing(raw);
      final restriction = await IstifhamRestriction.load();
      if (!mounted) return;
      setState(() {
        _pricing = p;
        _restriction = restriction;
        _type = p.types.isNotEmpty ? (p.types.first['id'] ?? '').toString() : '';
        _duration = p.durations.isNotEmpty ? (p.durations.first['minutes'] as num?)?.toInt() : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل جدول الأسعار';
        _loading = false;
      });
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _submit() async {
    if (_restriction.isActive) {
      _snack(_restriction.message);
      return;
    }
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (amount == null || amount <= 0) {
      _snack('اكتب سعر العرض');
      return;
    }
    if (_type.isEmpty || _duration == null) {
      _snack('اختر نوع الجلسة ومدتها');
      return;
    }
    if (_readyAt == null) {
      _snack('حدد وقت استعدادك للجلسة');
      return;
    }
    setState(() => _saving = true);
    try {
      final r = await _actions.call('submitOffer', {
        'requestId': widget.requestId,
        'amount': amount,
        'sessionType': _type,
        'sessionDuration': _duration,
        'readyAt': _webDateTime(_readyAt!),
        'source': 'app',
        if (_details.text.trim().isNotEmpty) 'details': _details.text.trim(),
      });
      if (!mounted) return;
      setState(() => _saving = false);
      final updated = r['updated'] == true;
      _snack(updated ? 'تم تحديث عرضك' : 'تم إرسال عرضك');
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر إرسال العرض');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _pricing;
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('تقديم عرض'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
            ]),
          );
        }
        return DesktopPage(
          maxWidth: 820,
          child: ListView(children: [
            if (widget.requestTitle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(widget.requestTitle, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              ),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const ValueKey('desktop-offer-type'),
                  value: _type.isEmpty ? null : _type,
                  decoration: InputDecoration(
                    labelText: p?.text('typeTitle', fallback: 'نوع الجلسة') ?? 'نوع الجلسة',
                    border: const OutlineInputBorder(),
                  ),
                  items: (p?.types ?? const [])
                      .map((t) => DropdownMenuItem(
                            value: (t['id'] ?? '').toString(),
                            child: Text((t['label'] ?? t['id'] ?? '').toString()),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _type = v ?? ''),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('desktop-offer-duration'),
                  value: _duration,
                  decoration: InputDecoration(
                    labelText: p?.text('durationTitle', fallback: 'مدة الجلسة') ?? 'مدة الجلسة',
                    border: const OutlineInputBorder(),
                  ),
                  items: (p?.durations ?? const [])
                      .map((d) => DropdownMenuItem(
                            value: (d['minutes'] as num?)?.toInt() ?? 0,
                            child: Text((d['label'] ?? '${d['minutes']}').toString()),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _duration = v),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('desktop-offer-amount'),
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'سعرك (ج.م) *', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('desktop-offer-ready'),
                  onPressed: () async {
                    final picked = await _pickDateTime(context, _readyAt ?? DateTime.now().add(const Duration(hours: 2)));
                    if (picked != null) setState(() => _readyAt = picked);
                  },
                  icon: const Icon(Icons.schedule),
                  label: Text(_readyAt == null ? 'وقت استعدادك *' : _fmt(_readyAt!)),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            TextField(
              controller: _details,
              minLines: 4,
              maxLines: 8,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'خطة الشرح (اختياري)',
                hintText: 'اشرح كيف ستساعد المستفهم...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (_restriction.isActive)
              IstifhamRestrictionBanner(
                restriction: _restriction,
                extra: 'مش هينفع تقدّم عرض جديد لحد ما التقييد يخلص.',
              ),
            Row(children: [
              FilledButton.icon(
                key: const ValueKey('desktop-offer-submit'),
                onPressed: (_saving || _restriction.isActive) ? null : _submit,
                icon: const Icon(Icons.send),
                label: Text(_saving ? 'جارٍ الإرسال...' : 'إرسال العرض'),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: () => context.pop(), child: const Text('إلغاء')),
            ]),
          ]),
        );
      }),
    );
  }
}
