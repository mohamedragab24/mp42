import 'package:flutter/material.dart';

import '../../desktop/desktop_video_surface.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// W-47: أحداث ما بعد الجلسة على ويندوز (كانت على أندرويد بس):
/// تقييم الجلسة (جودة + تقييم المُفهّم + تعليق + إخفاء الاسم) وشكوى على الجلسة.
class SessionFeedback {
  SessionFeedback._();

  static String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  /// بطاقة التقييم بعد إنهاء/مغادرة الجلسة.
  static Future<void> showRating(BuildContext context, String sessionId) async {
    if (sessionId.isEmpty) return;
    var quality = 5;
    var mufhemRating = 5;
    var anonymous = false;
    final comment = TextEditingController();
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('قيّم الجلسة'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Expanded(child: Text('جودة الجلسة')),
                _Stars(value: quality, onChanged: (v) => setS(() => quality = v)),
              ]),
              Row(children: [
                const Expanded(child: Text('تقييم المُفهّم')),
                _Stars(value: mufhemRating, onChanged: (v) => setS(() => mufhemRating = v)),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: comment,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'تعليق (اختياري)'),
              ),
              Row(children: [
                Checkbox(value: anonymous, onChanged: (v) => setS(() => anonymous = v ?? false)),
                const Expanded(child: Text('أخِف اسمي')),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بعدين')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرسال')),
          ],
        ),
      ),
    );
    final text = comment.text.trim();
    comment.dispose();
    if (sent != true) return;
    try {
      await DesktopActionsService.instance.call('submitRating', {
        'sessionId': sessionId,
        'quality': quality,
        'mufhemRating': mufhemRating,
        'comment': text,
        'anonymous': anonymous,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('شكرًا، اتسجل تقييمك.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إرسال التقييم: ${_msg(e)}')));
    }
  }

  /// شكوى على الجلسة (بتوصل للأدمن).
  static Future<void> fileComplaint(BuildContext context, String sessionId) async {
    if (sessionId.isEmpty) return;
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('شكوى على الجلسة'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اكتب المشكلة'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('إرسال')),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty) return;
    try {
      await DesktopActionsService.instance.call('fileSessionComplaint', {
        'sessionId': sessionId,
        'reason': reason,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وصلت شكوتك للإدارة.')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر إرسال الشكوى: ${_msg(e)}')));
    }
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 1; i <= 5; i++)
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => onChanged(i),
          icon: Icon(i <= value ? Icons.star : Icons.star_border, color: AppColors.gold, size: 20),
        ),
    ]);
  }
}

/// W-47 (بند ٤): مشاهدة تسجيل جلسة — getSessionRecordingUrl ثم نفس مشغل W-28.
class DesktopRecordingScreen extends StatefulWidget {
  const DesktopRecordingScreen({super.key, required this.sessionId, this.title = ''});

  final String sessionId;
  final String title;

  @override
  State<DesktopRecordingScreen> createState() => _DesktopRecordingScreenState();
}

class _DesktopRecordingScreenState extends State<DesktopRecordingScreen> {
  String _url = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await DesktopActionsService.instance.call('getSessionRecordingUrl', {'sessionId': widget.sessionId});
      final url = (d['url'] ?? d['recordingUrl'] ?? '').toString();
      if (!mounted) return;
      setState(() {
        _url = url;
        _loading = false;
        if (url.isEmpty) _error = 'التسجيل مش متاح للجلسة دي.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title.isEmpty ? 'تسجيل الجلسة' : widget.title, style: const TextStyle(color: Colors.white)),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator(color: Colors.white));
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            ),
          );
        }
        return DesktopVideoSurface(kind: 'recording', title: widget.title, url: _url);
      }),
    );
  }
}
