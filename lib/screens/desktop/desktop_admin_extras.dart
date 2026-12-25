import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// W-48: نواقص لوحة الأدمن على ويندوز — تسجيلات المحاضرات وشكاوى الجلسات.
///
/// الدوال المنشورة:
/// - `desktopAdminRecordings {status?, limit?}` → `{count, recordings:[{id, source,
///   requestId, sessionTitle, mufhemName, mustafhemName, status, startedAtMs,
///   endedAtMs, durationSec, sizeBytes, expiresAtMs, hasFile, playUrl,
///   downloadUrl, complaint}]}`. **downloadUrl دايمًا null** — التشغيل من
///   `playUrl` بس، والحذف بـ`adminDeleteLectureRecording {id}`.
/// - `desktopAdminComplaints` من غير `decision` = `{count, items:[{ref, type, status,
///   text, contactName, phone, userName, mufhemName, requestId, sessionTitle,
///   hasRecording, resolution, createdAtMs}]}`؛ ومع `decision`:
///   `resolve` + `requestId|ref`، أو `mark` + `ref` + `status`
///   (dismissed|banned|reviewed|approved|returned)، أو `warn` + `ref` +
///   `lecturerUid` + `note|reason`.

String _two(int n) => n.toString().padLeft(2, '0');

String _fmtMs(dynamic v) {
  final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  if (ms == null || ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  return '${d.year}/${_two(d.month)}/${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
}

String _fmtDuration(dynamic v) {
  final s = v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
  if (s <= 0) return '';
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  if (h > 0) return '$h س ${_two(m)} د';
  if (m > 0) return '$m د ${_two(sec)} ث';
  return '$sec ث';
}

String _fmtSize(dynamic v) {
  final b = v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  if (b <= 0) return '';
  const kb = 1024.0;
  if (b < kb * kb) return '${(b / kb).toStringAsFixed(0)} ك.ب';
  if (b < kb * kb * kb) return '${(b / (kb * kb)).toStringAsFixed(1)} م.ب';
  return '${(b / (kb * kb * kb)).toStringAsFixed(2)} ج.ب';
}

String _recStatusLabel(String s) => switch (s) {
      'ready' || 'active' || 'available' || 'completed' => 'متاح',
      'processing' || 'uploading' || 'pending' => 'بيتجهّز',
      'failed' || 'error' => 'فشل',
      'expired' || 'deleted' => 'منتهي',
      '' => '—',
      _ => s,
    };

String _complaintStatusLabel(String s) => switch (s) {
      'open' || 'pending' => 'مفتوحة',
      'resolved' => 'اتحلت',
      'dismissed' => 'اتقفلت بدون إجراء',
      'banned' => 'حظر',
      'reviewed' => 'ات راجعت',
      'approved' => 'مقبولة',
      'returned' => 'مردودة',
      '' => '—',
      _ => s,
    };

String _complaintTypeLabel(String s) => switch (s) {
      'session' => 'شكوى جلسة',
      'lecturer' || 'mufhem' => 'شكوى على مُفهّم',
      'work' => 'شكوى على عمل',
      '' => 'شكوى',
      _ => s,
    };

bool _hasComplaint(dynamic v) {
  if (v == true) return true;
  if (v is Map) return v.isNotEmpty;
  if (v is String) return v.trim().isNotEmpty && v.trim() != 'false';
  return false;
}

/// تسجيلات المحاضرات: `desktopAdminRecordings` مع فلتر حالة وحد أقصى للعدد.
class DesktopAdminRecordingsScreen extends StatefulWidget {
  const DesktopAdminRecordingsScreen({super.key});

  @override
  State<DesktopAdminRecordingsScreen> createState() => _DesktopAdminRecordingsScreenState();
}

class _DesktopAdminRecordingsScreenState extends State<DesktopAdminRecordingsScreen> {
  List<Map<String, dynamic>> _items = const [];
  int _count = 0;
  bool _loading = true;
  String? _error;

  /// '' = الكل. القيم بتيجي من السيرفر نفسه، فمفيش قايمة مكتوبة بالغلط.
  String _status = '';
  int _limit = 100;
  static const _limits = <int>[50, 100, 200, 500];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DesktopActionsService.instance.call('desktopAdminRecordings', {
        if (_status.isNotEmpty) 'status': _status,
        'limit': _limit,
      });
      final list = (r['recordings'] ?? r['items'] ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      final c = r['count'];
      if (!mounted) return;
      setState(() {
        _items = list;
        _count = c is num ? c.toInt() : list.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل التسجيلات: ${_msg(e)}';
      });
    }
  }

  /// الحالات المتاحة = اللي راجعة فعلًا + الحالة المختارة (عشان الفلتر يفضل ظاهر).
  List<String> get _statuses {
    final s = <String>{};
    for (final r in _items) {
      final v = (r['status'] ?? '').toString().trim();
      if (v.isNotEmpty) s.add(v);
    }
    if (_status.isNotEmpty) s.add(_status);
    final list = s.toList()..sort();
    return list;
  }

  Future<void> _play(Map<String, dynamic> rec) async {
    final raw = (rec['playUrl'] ?? '').toString().trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('التسجيل مالوش رابط تشغيل.')));
      return;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('المتصفح مفتحش الرابط.')));
    }
  }

  Future<void> _delete(Map<String, dynamic> rec) async {
    final id = (rec['id'] ?? '').toString();
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف التسجيل'),
        content: const Text('هيتشال التسجيل من التخزين نهائيًا. متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DesktopActionsService.instance.call('adminDeleteLectureRecording', {'id': id});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتمسح التسجيل.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحذف: ${_msg(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_loading ? 'تسجيلات المحاضرات' : 'تسجيلات المحاضرات ($_count)'),
        centerTitle: true,
        actions: [
          PopupMenuButton<int>(
            key: const ValueKey('admin-recordings-limit'),
            tooltip: 'أقصى عدد',
            initialValue: _limit,
            onSelected: (v) {
              setState(() => _limit = v);
              _load();
            },
            itemBuilder: (_) => [
              for (final l in _limits) PopupMenuItem(value: l, child: Text('$l تسجيل')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(child: Text('$_limit', style: const TextStyle(fontWeight: FontWeight.w800))),
            ),
          ),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    label: const Text('الكل'),
                    selected: _status.isEmpty,
                    onSelected: (_) {
                      if (_status.isEmpty) return;
                      setState(() => _status = '');
                      _load();
                    },
                  ),
                ),
                for (final s in _statuses)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(_recStatusLabel(s)),
                      selected: _status == s,
                      onSelected: (_) {
                        setState(() => _status = s);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('مفيش تسجيلات.', style: TextStyle(color: AppColors.muted)));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) => _card(_items[i]),
        );
      }),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final id = (r['id'] ?? '').toString();
    final title = (r['sessionTitle'] ?? '').toString().trim();
    final mufhem = (r['mufhemName'] ?? '').toString().trim();
    final mustafhem = (r['mustafhemName'] ?? '').toString().trim();
    final status = (r['status'] ?? '').toString().trim();
    final started = _fmtMs(r['startedAtMs']);
    final ended = _fmtMs(r['endedAtMs']);
    final duration = _fmtDuration(r['durationSec']);
    final size = _fmtSize(r['sizeBytes']);
    final expires = _fmtMs(r['expiresAtMs']);
    final hasFile = r['hasFile'] == true;
    final play = (r['playUrl'] ?? '').toString().trim();
    final complaint = _hasComplaint(r['complaint']);
    final complaintText = r['complaint'] is Map ? (r['complaint'] as Map)['text'] : null;

    return Card(
      key: ValueKey('admin-recording-$id'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.video_library_outlined, color: AppColors.primaryDark),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title.isEmpty ? 'تسجيل بدون عنوان' : title,
                style: const TextStyle(fontWeight: FontWeight.w800),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(_recStatusLabel(status), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: [
            if (mufhem.isNotEmpty) _chip('المُفهّم: $mufhem'),
            if (mustafhem.isNotEmpty) _chip('المُستفهِم: $mustafhem'),
            if (duration.isNotEmpty) _chip('المدة $duration'),
            if (size.isNotEmpty) _chip(size),
            if (started.isNotEmpty) _chip('بدأ $started'),
            if (ended.isNotEmpty) _chip('انتهى $ended'),
            if (expires.isNotEmpty) _chip('ينتهي التخزين $expires'),
            _chip(hasFile ? 'الملف موجود' : 'مفيش ملف'),
          ]),
          if (complaint)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                complaintText is String && complaintText.trim().isNotEmpty
                    ? 'عليها شكوى: ${complaintText.trim()}'
                    : 'عليها شكوى',
                style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton.icon(
              key: ValueKey('admin-recording-play-$id'),
              onPressed: play.isEmpty ? null : () => _play(r),
              icon: const Icon(Icons.play_circle_outline, size: 18),
              label: const Text('تشغيل'),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              key: ValueKey('admin-recording-delete-$id'),
              onPressed: () => _delete(r),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('حذف'),
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFC62828)),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _chip(String text) => Text(text, style: const TextStyle(fontSize: 12, color: AppColors.muted));
}

/// شكاوى الجلسات: `desktopAdminComplaints` — القائمة من غير `decision`،
/// والقرارات بـ`decision: resolve|mark|warn`.
class DesktopAdminComplaintsScreen extends StatefulWidget {
  const DesktopAdminComplaintsScreen({super.key});

  @override
  State<DesktopAdminComplaintsScreen> createState() => _DesktopAdminComplaintsScreenState();
}

class _DesktopAdminComplaintsScreenState extends State<DesktopAdminComplaintsScreen> {
  List<Map<String, dynamic>> _items = const [];
  int _count = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DesktopActionsService.instance.call('desktopAdminComplaints', const {});
      final list = (r['items'] ?? r['complaints'] ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      final c = r['count'];
      if (!mounted) return;
      setState(() {
        _items = list;
        _count = c is num ? c.toInt() : list.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل الشكاوى: ${_msg(e)}';
      });
    }
  }

  String _refOf(Map<String, dynamic> c) => (c['ref'] ?? '').toString().trim();
  String _requestIdOf(Map<String, dynamic> c) => (c['requestId'] ?? '').toString().trim();

  /// قرار واحد على السيرفر، وبعده إعادة تحميل القائمة.
  Future<void> _decide(Map<String, dynamic> payload, String okText) async {
    setState(() => _busy = true);
    try {
      await DesktopActionsService.instance.call('desktopAdminComplaints', payload);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(okText)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر تنفيذ القرار: ${_msg(e)}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resolve(Map<String, dynamic> c) async {
    final ctrl = TextEditingController();
    final resolution = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حل الشكوى'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ملخص الحل (اختياري)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('تم الحل')),
        ],
      ),
    );
    ctrl.dispose();
    if (resolution == null) return;
    await _decide({
      'decision': 'resolve',
      if (_requestIdOf(c).isNotEmpty) 'requestId': _requestIdOf(c),
      if (_refOf(c).isNotEmpty) 'ref': _refOf(c),
      if (resolution.isNotEmpty) 'resolution': resolution,
    }, 'اتحلت الشكوى.');
  }

  Future<void> _mark(Map<String, dynamic> c, String status) async {
    final ref = _refOf(c);
    if (ref.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الشكوى ملهاش مرجع (ref).')));
      return;
    }
    await _decide({'decision': 'mark', 'ref': ref, 'status': status}, 'اتسجلت الحالة: ${_complaintStatusLabel(status)}.');
  }

  /// التحذير محتاج `lecturerUid`؛ لو مش راجع في القائمة بنطلبه من الأدمن.
  Future<void> _warn(Map<String, dynamic> c) async {
    final ref = _refOf(c);
    if (ref.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الشكوى ملهاش مرجع (ref).')));
      return;
    }
    final known = ['lecturerUid', 'mufhemUid', 'teacherUid']
        .map((k) => (c[k] ?? '').toString().trim())
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final uidCtrl = TextEditingController(text: known);
    final noteCtrl = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحذير المُفهّم'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: uidCtrl,
              decoration: const InputDecoration(labelText: 'معرّف المُفهّم (lecturerUid)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'نص التحذير'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرسال التحذير')),
        ],
      ),
    );
    final uid = uidCtrl.text.trim();
    final note = noteCtrl.text.trim();
    uidCtrl.dispose();
    noteCtrl.dispose();
    if (send != true) return;
    if (uid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('معرّف المُفهّم مطلوب للتحذير.')));
      return;
    }
    await _decide({
      'decision': 'warn',
      'ref': ref,
      'lecturerUid': uid,
      if (note.isNotEmpty) 'note': note,
    }, 'اتسجل التحذير.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_loading ? 'شكاوى الجلسات' : 'شكاوى الجلسات ($_count)'),
        centerTitle: true,
        actions: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            ),
          IconButton(onPressed: _loading || _busy ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('مفيش شكاوى.', style: TextStyle(color: AppColors.muted)));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) => _card(_items[i]),
        );
      }),
    );
  }

  Widget _card(Map<String, dynamic> c) {
    final ref = _refOf(c);
    final key = ref.isEmpty ? _requestIdOf(c) : ref;
    final type = (c['type'] ?? '').toString();
    final status = (c['status'] ?? '').toString();
    final text = (c['text'] ?? '').toString().trim();
    final contactName = (c['contactName'] ?? '').toString().trim();
    final phone = (c['phone'] ?? '').toString().trim();
    final userName = (c['userName'] ?? '').toString().trim();
    final mufhemName = (c['mufhemName'] ?? '').toString().trim();
    final session = (c['sessionTitle'] ?? '').toString().trim();
    final hasRecording = c['hasRecording'] == true;
    final resolution = (c['resolution'] ?? '').toString().trim();
    final created = _fmtMs(c['createdAtMs']);

    return Card(
      key: ValueKey('admin-complaint-$key'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.report_gmailerrorred_outlined, color: Colors.redAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                session.isEmpty ? _complaintTypeLabel(type) : '${_complaintTypeLabel(type)} · $session',
                style: const TextStyle(fontWeight: FontWeight.w800),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFFEECEC), borderRadius: BorderRadius.circular(20)),
              child: Text(_complaintStatusLabel(status),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFB91C1C))),
            ),
          ]),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.5)),
            ),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 4, children: [
            if (userName.isNotEmpty) _chip('المُشتكي: $userName'),
            if (contactName.isNotEmpty && contactName != userName) _chip('للتواصل: $contactName'),
            if (phone.isNotEmpty) _chip(phone),
            if (mufhemName.isNotEmpty) _chip('المُفهّم: $mufhemName'),
            if (created.isNotEmpty) _chip(created),
            _chip(hasRecording ? 'فيه تسجيل' : 'مفيش تسجيل'),
            if (ref.isNotEmpty) _chip('المرجع: $ref'),
          ]),
          if (resolution.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('الحل: $resolution', style: const TextStyle(fontSize: 12.5, color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton.icon(
              key: ValueKey('admin-resolve-$key'),
              onPressed: _busy ? null : () => _resolve(c),
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('تم الحل'),
            ),
            TextButton.icon(
              key: ValueKey('admin-warn-$key'),
              onPressed: _busy ? null : () => _warn(c),
              icon: const Icon(Icons.campaign_outlined, size: 18),
              label: const Text('تحذير'),
            ),
            PopupMenuButton<String>(
              key: ValueKey('admin-mark-$key'),
              tooltip: 'تسجيل حالة',
              enabled: !_busy,
              onSelected: (v) => _mark(c, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'reviewed', child: Text('ات راجعت')),
                PopupMenuItem(value: 'approved', child: Text('مقبولة')),
                PopupMenuItem(value: 'returned', child: Text('مردودة')),
                PopupMenuItem(value: 'dismissed', child: Text('اتقفلت بدون إجراء')),
                PopupMenuItem(value: 'banned', child: Text('حظر')),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text('تسجيل حالة', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _chip(String text) => Text(text, style: const TextStyle(fontSize: 12, color: AppColors.muted));
}
