// مشغل الدرس على سطح المكتب (ويندوز): بياخد رابط تشغيل موقّع من السيرفر
// (getDesktopPlayback) وبيجدده كل دقيقة (renewDesktopPlayback)، وبيقفل الجلسة
// لما الشاشة تتقفل. العلامة المائية باسم الطالب ورقمه التعريفي بتتعرض فوق الفيديو.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../services/desktop_api_service.dart';
import '../../services/device_lock_service.dart';
import '../../theme/app_theme.dart';

class DesktopLessonScreen extends StatefulWidget {
  const DesktopLessonScreen({super.key, required this.courseId, required this.lessonId});

  final String courseId;
  final String lessonId;

  @override
  State<DesktopLessonScreen> createState() => _DesktopLessonScreenState();
}

class _DesktopLessonScreenState extends State<DesktopLessonScreen> {
  final _api = DesktopApiService();
  Player? _player;
  VideoController? _video;
  Timer? _renewTimer;
  String _sessionId = '';
  String _deviceId = '';
  String _title = '';
  String _watermark = '';
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _deviceId = await DeviceLockService.deviceId();
      final res = await _api.playback(courseId: widget.courseId, lessonId: widget.lessonId, deviceId: _deviceId);
      if (res['allowed'] != true) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = (res['message'] ?? 'المحتوى ده متاح على تطبيق الموبايل بس.').toString();
        });
        return;
      }
      final url = (res['url'] ?? '').toString();
      if (url.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'مفيش رابط تشغيل متاح للدرس ده.';
        });
        return;
      }
      _sessionId = (res['sessionId'] ?? '').toString();
      _title = (res['itemTitle'] ?? '').toString();
      final wm = (res['watermark'] as Map?) ?? const {};
      final wmName = (wm['name'] ?? '').toString();
      final wmId = (wm['publicId'] ?? '').toString();
      _watermark = [wmName, wmId].where((e) => e.isNotEmpty).join(' • ');

      final player = Player();
      final video = VideoController(player);
      await player.open(Media(url), play: true);
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _video = video;
        _loading = false;
        _notice = (res['replacedOther'] == true) ? 'الجلسة كانت مفتوحة على جهاز تاني، واتنقلت للجهاز ده.' : null;
      });

      final renewMs = res['renewInMs'];
      final every = renewMs is num && renewMs >= 15000 ? Duration(milliseconds: renewMs.toInt()) : const Duration(minutes: 1);
      _renewTimer = Timer.periodic(every, (_) => _renew());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر تشغيل الدرس: $e';
      });
    }
  }

  Future<void> _renew() async {
    if (_sessionId.isEmpty) return;
    try {
      final res = await _api.renewPlayback(
        courseId: widget.courseId,
        lessonId: widget.lessonId,
        sessionId: _sessionId,
        deviceId: _deviceId,
      );
      final ok = res['ok'] != false;
      if (!ok) {
        _renewTimer?.cancel();
        if (!mounted) return;
        setState(() {
          _notice = (res['message'] ?? 'الجلسة اتقفلت لأنها اتفتحت على جهاز تاني.').toString();
        });
        await _player?.pause();
      }
    } catch (_) {
      // انقطاع شبكة مؤقت: الرابط الحالي لسه صالح لحد ١٥ دقيقة، وبنحاول تاني في الدورة الجاية.
    }
  }

  @override
  void dispose() {
    _renewTimer?.cancel();
    final p = _player;
    if (p != null) {
      p.dispose();
      // بنبلّغ السيرفر إن الجلسة اتقفلت (بأحسن جهد، مش بنستنى الرد).
      _api.endPlayback(courseId: widget.courseId, lessonId: widget.lessonId, deviceId: _deviceId);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(_title.isEmpty ? 'الدرس' : _title, style: const TextStyle(color: Colors.white)),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(
        builder: (context) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator(color: Colors.white));
          }
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.lock_outline, color: Colors.white70, size: 44),
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => context.pop(),
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                    child: const Text('رجوع'),
                  ),
                ]),
              ),
            );
          }
          return Stack(
            children: [
              Positioned.fill(
                child: _video == null
                    ? const SizedBox.shrink()
                    : Video(
                        controller: _video!,
                        controls: AdaptiveVideoControls,
                        key: const ValueKey('desktop-video'),
                      ),
              ),
              if (_watermark.isNotEmpty)
                Positioned(
                  top: 12,
                  left: 12,
                  child: IgnorePointer(
                    child: Text(
                      _watermark,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              if (_notice != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: AppColors.primaryDark.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(12)),
                    child: Text(_notice!, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
