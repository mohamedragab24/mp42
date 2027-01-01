import 'package:flutter/material.dart';

import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// رصيد الجلسات المباشرة للمجموعة على ويندوز (W-16).
///
/// العقد مع السيرفر:
/// - `getLiveSessionCredit {groupId}` → `{credit:{available,reserved,review}, movements[], bookings[], texts}`
/// - `bookLiveSession {groupId, type:'audio'|'video', recording, hours}` → `{bookingId, cost, attendees, beforeStartText}`
/// - `endLiveSession {groupId, bookingId, attendeesActual, endedEarly, fullDuration}` → `{refund, charged, reason}`
/// التسوية محتاجة `bookingId` و`attendeesActual`؛ من غيرهم السيرفر بيرفض أو بيحسب غلط.
class DesktopSessionCreditScreen extends StatefulWidget {
  const DesktopSessionCreditScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<DesktopSessionCreditScreen> createState() => _DesktopSessionCreditScreenState();
}

class _DesktopSessionCreditScreenState extends State<DesktopSessionCreditScreen> {
  final _api = DesktopApiService();

  /// الرصيد زي ما السيرفر بيرجّعه جوه `credit`: {available, reserved, review} بالجنيه.
  Map<String, dynamic> _credit = const {};
  /// حركة الرصيد: `movements` في الرد الرسمي، و`log` احتياطي.
  List<Map<String, dynamic>> _movements = const [];
  /// حجوزات المجموعة: `bookings`.
  List<Map<String, dynamic>> _bookings = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _msg;

  int _hours = 1;
  bool _recording = false;
  /// النوع المسموح على السيرفر: audio | video (أي قيمة تانية بترجع bad_type).
  String _type = 'audio';
  /// آخر حجز اتعمل من الشاشة — التسوية بتحتاج معرّفه وعدد الحاضرين.
  String? _bookingId;
  int? _bookingAttendees;

  @override
  void initState() {
    super.initState();
    _load();
  }

  num _numOf(dynamic v) => v is num ? v : num.tryParse('${v ?? 0}') ?? 0;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Map<String, dynamic> credit = const {};
      String? loadError;
      try {
        credit = await _api.call('getLiveSessionCredit', {'groupId': widget.groupId});
      } catch (e) {
        // مانعرضش «٠» كأنه رصيد حقيقي: لو الدالة مش منشورة أو النداء فشل، بنقول كده.
        loadError = e is DesktopApiException ? e.message : '$e';
      }
      List<Map<String, dynamic>> list(dynamic raw) =>
          raw is List ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
      if (!mounted) return;
      final rawCredit = credit['credit'];
      setState(() {
        _credit = rawCredit is Map ? Map<String, dynamic>.from(rawCredit) : const <String, dynamic>{};
        _movements = list(credit['movements'] ?? credit['log']);
        _bookings = list(credit['bookings']);
        _error = loadError == null ? null : 'تعذّر تحميل الرصيد: $loadError';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الرصيد: $e';
      });
    }
  }

  Future<void> _book() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final r = await _api.call('bookLiveSession', {
        'groupId': widget.groupId,
        'type': _type,
        'recording': _recording,
        'hours': _hours,
      });
      final ok = r['ok'] != false;
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (ok) {
          final id = (r['bookingId'] ?? '').toString().trim();
          if (id.isNotEmpty) _bookingId = id;
          final a = r['attendees'];
          _bookingAttendees = a is num ? a.toInt() : int.tryParse('${a ?? ''}');
        }
        _msg = ok
            ? 'تم حجز الجلسة${_numOf(r['cost']) > 0 ? ' بتكلفة ${_numOf(r['cost']).toStringAsFixed(0)} ج.م' : ''}.'
            : ((r['message'] ?? r['code'] ?? 'مش قادر يحجز الجلسة').toString());
      });
      if (ok) await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = e is DesktopApiException ? e.message : 'تعذّر حجز الجلسة: $e';
      });
    }
  }

  Future<void> _endSession() async {
    // التسوية محتاجة معرّف الحجز: آخر حجز من الشاشة، وإلا آخر حجز «محجوز» في القايمة.
    final reserved = _bookings.firstWhere(
      (b) => (b['status'] ?? '').toString() == 'reserved',
      orElse: () => const <String, dynamic>{},
    );
    final mine = (_bookingId ?? '').trim();
    final bookingId = mine.isNotEmpty ? mine : (reserved['id'] ?? '').toString().trim();
    if (bookingId.isEmpty) {
      setState(() => _msg = 'مفيش حجز مفتوح تسوّيه. احجز جلسة الأول.');
      return;
    }
    // عدد الحاضرين الفعلي لازم يتبعت ويبقى صح: السيرفر بيحسب التكلفة بنسبته، ولو وصل صفر بيرجّع الرصيد كله.
    final booked = reserved['attendees'];
    final planned = _bookingAttendees ?? (booked is num ? booked.toInt() : int.tryParse('${booked ?? ''}'));
    if (planned == null || planned <= 0) {
      setState(() => _msg = 'مش قادر أحدد عدد حاضرين الحجز، فمش هعمل تسوية من غير الرقم الصح.');
      return;
    }
    // بنسأل صاحب المجموعة عن العدد اللي حضر فعلًا، عشان التسوية ماتتحسبش على رقم افتراضي.
    final attendees = await _askAttendees(planned);
    if (attendees == null || !mounted) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final r = await _api.call('endLiveSession', {
        'groupId': widget.groupId,
        'bookingId': bookingId,
        'attendeesActual': attendees,
        'endedEarly': false,
        'fullDuration': true,
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        final refund = _numOf(r['refund']);
        _msg = refund > 0
            ? 'تم إنهاء الجلسة. رجع للرصيد ${refund.toStringAsFixed(0)} ج.م.'
            : (r['message'] ?? 'تم إنهاء الجلسة بتسوية الرصيد.').toString();
        _bookingId = null;
        _bookingAttendees = null;
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = e is DesktopApiException ? e.message : 'تعذّر إنهاء الجلسة: $e';
      });
    }
  }

  /// عدد الحاضرين الفعلي للتسوية. بيرجع null لو المستخدم لغى.
  Future<int?> _askAttendees(int planned) async {
    final ctl = TextEditingController(text: '$planned');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسوية الجلسة'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('الحجز على $planned حاضر. اكتب عدد الطلاب اللي حضروا فعلًا، والتكلفة بتتحسب بنسبتهم والباقي بيرجع للرصيد.',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('session-credit-attendees'),
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'عدد الحاضرين', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تم')),
        ],
      ),
    );
    final value = int.tryParse(ctl.text.trim());
    ctl.dispose();
    if (!mounted) return null;
    if (ok != true) return null;
    if (value == null || value < 0 || value > planned) {
      setState(() => _msg = 'عدد الحاضرين لازم يكون بين ٠ و$planned.');
      return null;
    }
    return value;
  }

  String _fmtMs(dynamic v) {
    final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (ms == null || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  String _statusLabel(String s) => switch (s) {
        'reserved' => 'محجوز',
        'completed' => 'منتهية',
        'in_review' => 'قيد المراجعة',
        'canceled' || 'cancelled' => 'ملغية',
        _ => s,
      };

  String _bookingTitle(Map<String, dynamic> b) {
    final type = (b['type'] ?? '').toString();
    final label = type == 'video' ? 'جلسة فيديو' : (type == 'audio' ? 'جلسة صوتية' : 'جلسة');
    final hours = _numOf(b['hours']).toStringAsFixed(0);
    return '$label · $hours ساعة${b['recording'] == true ? ' · مع تسجيل' : ''}';
  }

  String _bookingSubtitle(Map<String, dynamic> b) => [
        _statusLabel((b['status'] ?? '').toString()),
        if (_numOf(b['cost']) > 0) '${_numOf(b['cost']).toStringAsFixed(0)} ج.م',
        if (_numOf(b['refund']) > 0) 'مرتجع ${_numOf(b['refund']).toStringAsFixed(0)} ج.م',
      ].where((e) => e.isNotEmpty).join(' · ');

  String _movementLabel(Map<String, dynamic> m) => switch ((m['kind'] ?? '').toString()) {
        'topup' => 'شحن رصيد${(m['orderNumber'] ?? '').toString().isEmpty ? '' : ' · ${m['orderNumber']}'}',
        'reserve' => 'حجز جلسة',
        'refund' => 'مرتجع جلسة',
        'spend' => 'خصم جلسة',
        final other => other,
      };

  @override
  Widget build(BuildContext context) {
    // كل الأرقام من `credit` زي ما السيرفر بيرجّعها (بالجنيه، مش بالدقايق).
    final available = _numOf(_credit['available']);
    final reservedTotal = _numOf(_credit['reserved']);
    final reviewTotal = _numOf(_credit['review']);
    return Scaffold(
      appBar: AppBar(title: const Text('رصيد الجلسات المباشرة'), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 10),
                    FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                  ]),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const Icon(Icons.account_balance_wallet_outlined, color: AppColors.primaryDark),
                            const SizedBox(width: 10),
                            Text('الرصيد المتاح: ${available.toStringAsFixed(0)} ج.م',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                          ]),
                          const SizedBox(height: 6),
                          Text('المحجوز: ${reservedTotal.toStringAsFixed(0)} ج.م · قيد المراجعة: ${reviewTotal.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text('احجز جلسة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Text('النوع: '),
                      const SizedBox(width: 8),
                      DropdownButton<String>(
                        key: const ValueKey('session-credit-type'),
                        value: _type,
                        items: const [
                          DropdownMenuItem(value: 'audio', child: Text('جلسة صوتية')),
                          DropdownMenuItem(value: 'video', child: Text('جلسة فيديو')),
                        ],
                        onChanged: _busy ? null : (v) => setState(() => _type = v ?? 'audio'),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Text('المدة: '),
                      DropdownButton<int>(
                        value: _hours,
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('ساعة')),
                          DropdownMenuItem(value: 2, child: Text('ساعتين')),
                          DropdownMenuItem(value: 3, child: Text('٣ ساعات')),
                        ],
                        onChanged: (v) => setState(() => _hours = v ?? 1),
                      ),
                      const SizedBox(width: 16),
                      Checkbox(
                        value: _recording,
                        onChanged: (v) => setState(() => _recording = v ?? false),
                      ),
                      const Text('مع تسجيل'),
                    ]),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _busy ? null : _book,
                        child: const Text('احجز جلسة'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: _busy ? null : _endSession,
                        child: const Text('إنهاء الجلسة بتسوية'),
                      ),
                    ),
                    if (_msg != null) ...[
                      const SizedBox(height: 12),
                      Text(_msg!, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                    if (_bookings.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const Text('الجلسات', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ..._bookings.take(10).map((s) => ListTile(
                            leading: const Icon(Icons.videocam_outlined),
                            title: Text(_bookingTitle(s)),
                            subtitle: Text(_bookingSubtitle(s)),
                            trailing: Text(_fmtMs(s['createdAtMs'])),
                          )),
                    ],
                    if (_movements.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const Text('حركة الرصيد', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ..._movements.take(20).map((h) => ListTile(
                            leading: const Icon(Icons.swap_vert),
                            title: Text('${_numOf(h['amount']).toStringAsFixed(0)} ج.م'),
                            subtitle: Text(_movementLabel(h)),
                            trailing: Text(_fmtMs(h['atMs'])),
                          )),
                    ],
                  ],
                ),
    );
  }
}
