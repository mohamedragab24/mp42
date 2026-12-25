import 'package:flutter/material.dart';

import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// رصيد الجلسات المباشرة للمجموعة على ويندوز (W-16).
///
/// getLiveSessionCredit (الرصيد والحركة) + bookLiveSession (حجز) + endLiveSession (إنهاء بتسوية).
class DesktopSessionCreditScreen extends StatefulWidget {
  const DesktopSessionCreditScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<DesktopSessionCreditScreen> createState() => _DesktopSessionCreditScreenState();
}

class _DesktopSessionCreditScreenState extends State<DesktopSessionCreditScreen> {
  final _api = DesktopApiService();

  Map<String, dynamic> _credit = const {};
  List<Map<String, dynamic>> _history = const [];
  List<Map<String, dynamic>> _sessions = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _msg;

  int _hours = 1;
  bool _recording = false;
  String _type = 'group';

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
      try {
        credit = await _api.call('getLiveSessionCredit', {'groupId': widget.groupId});
      } catch (_) {}
      List<Map<String, dynamic>> list(dynamic raw) =>
          raw is List ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
      if (!mounted) return;
      setState(() {
        _credit = credit;
        _history = list(credit['history'] ?? credit['transactions'] ?? credit['movements']);
        _sessions = list(credit['sessions'] ?? credit['bookings']);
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
        _msg = ok
            ? 'تم حجز الجلسة${_numOf(r['cost']) > 0 ? ' بتكلفة ${_numOf(r['cost']).toStringAsFixed(0)} ج.م' : ''}.'
            : ((r['message'] ?? 'مش قادر يحجز الجلسة').toString());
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
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final r = await _api.call('endLiveSession', {'groupId': widget.groupId});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = (r['message'] ?? 'تم إنهاء الجلسة بتسوية الرصيد.').toString();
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

  @override
  Widget build(BuildContext context) {
    final balance = _numOf(_credit['remainingMinutes'] ?? _credit['minutes'] ?? _credit['balance']);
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
                        child: Row(children: [
                          const Icon(Icons.timer_outlined, color: AppColors.primaryDark),
                          const SizedBox(width: 10),
                          Text('الرصيد الحالي: ${balance.toStringAsFixed(0)} دقيقة',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text('احجز جلسة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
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
                    if (_sessions.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const Text('الجلسات', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ..._sessions.take(10).map((s) => ListTile(
                            leading: const Icon(Icons.videocam_outlined),
                            title: Text((s['title'] ?? s['type'] ?? 'جلسة').toString()),
                            subtitle: Text((s['status'] ?? '').toString()),
                            trailing: Text((s['startAt'] ?? s['date'] ?? '').toString()),
                          )),
                    ],
                    if (_history.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      const Text('حركة الرصيد', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ..._history.take(20).map((h) => ListTile(
                            leading: const Icon(Icons.swap_vert),
                            title: Text('${_numOf(h['minutes']).toStringAsFixed(0)} دقيقة'),
                            subtitle: Text((h['reason'] ?? h['note'] ?? '').toString()),
                            trailing: Text((h['createdAt'] ?? '').toString()),
                          )),
                    ],
                  ],
                ),
    );
  }
}
