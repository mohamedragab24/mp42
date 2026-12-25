// مشغل الدرس على سطح المكتب (ويندوز): بياخد رابط تشغيل موقّع من السيرفر
// (getDesktopPlayback) وبيجدده كل دقيقة (renewDesktopPlayback)، وبيقفل الجلسة
// لما الشاشة تتقفل. العلامة المائية باسم الطالب ورقمه التعريفي بتتعرض فوق الفيديو.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import '../../desktop/desktop_video_controls.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/device_lock_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/moving_watermark.dart';

class DesktopLessonScreen extends StatefulWidget {
  const DesktopLessonScreen({super.key, required this.courseId, required this.lessonId, this.kind = 'course'});

  final String courseId;
  final String lessonId;
  /// course | group — بيحدد مصدر الصلاحية على السيرفر.
  final String kind;

  @override
  State<DesktopLessonScreen> createState() => _DesktopLessonScreenState();
}

class _DesktopLessonScreenState extends State<DesktopLessonScreen> {
  final _api = DesktopApiService();
  Player? _player;
  VideoController? _video;
  Timer? _renewTimer;
  Timer? _progressTimer;
  StreamSubscription<bool>? _doneSub;
  bool _reportedDone = false;
  String _sessionId = '';
  String _deviceId = '';
  String _title = '';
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
      final res = await _api.playback(courseId: widget.courseId, lessonId: widget.lessonId, deviceId: _deviceId, kind: widget.kind);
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
      _watchProgress(player);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر تشغيل الدرس: $e';
      });
    }
  }

  /// التقدم بالدقايق: الموبايل بيسجّل إتمام الدرس بس، وويندوز مكانش بيسجّل أي
  /// حاجة. بنبعت ثواني المشاهدة الفعلية كل دقيقة (reportWatchTime) عشان نسبة
  /// التقدم بالدقايق تتحدث، وبنسجّل الإتمام لما الفيديو يخلص (reportLessonProgress).
  void _watchProgress(Player player) {
    if (widget.kind != 'course') return;
    // W-35: بنبعت الثواني اللي اتشافت فعلاً (فرق الموضع عن آخر إرسال)، مش ٦٠ ثابتة.
    var lastSent = player.state.position;
    _progressTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!player.state.playing) {
        lastSent = player.state.position;
        return;
      }
      final now = player.state.position;
      var delta = (now - lastSent).inSeconds;
      if (delta <= 0) return;
      if (delta > 180) delta = 180; // حد السيرفر لكل نداء
      lastSent = now;
      DesktopActionsService.instance
          .reportWatchTime(courseId: widget.courseId, lessonId: widget.lessonId, seconds: delta)
          .catchError((_) => <String, dynamic>{});
    });
    _doneSub = player.stream.completed.listen((done) {
      if (done && !_reportedDone) _reportCompleted();
    });
  }

  void _reportCompleted() {
    _reportedDone = true;
    DesktopActionsService.instance
        .reportLessonProgress(courseId: widget.courseId, lessonId: widget.lessonId, completed: true)
        .then((res) {
      if (!mounted) return;
      final certId = (res['certificateId'] ?? '').toString();
      if (certId.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('مبروك! الكورس خلص والشهادة جاهزة في «شهاداتي».')),
        );
      } else if (res['finalExamRequired'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('باقي الاختبار النهائي عشان تاخد الشهادة.')),
        );
      }
    }).catchError((_) {
      // رفض من السيرفر (زي اختبار نصفي ناقص) أو انقطاع شبكة: مش بنقفل الفيديو.
    });
  }

  Future<void> _renew() async {
    if (_sessionId.isEmpty) return;
    try {
      final res = await _api.renewPlayback(
        courseId: widget.courseId,
        lessonId: widget.lessonId,
        sessionId: _sessionId,
        deviceId: _deviceId,
        kind: widget.kind,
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
    _progressTimer?.cancel();
    _doneSub?.cancel();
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
                        controls: NoVideoControls,
                        key: const ValueKey('desktop-video'),
                      ),
              ),
              // نفس علامة الموبايل بالحرف: نسخ متعددة بتتنقل مكانها كل ٥ ثواني،
              // وفيها الاسم والرقم التعريفي والموبايل والإيميل والـIP.
              const Positioned.fill(child: IgnorePointer(child: MovingWatermark(extra: '', copies: 3))),
              // W-27/W-28: نفس التحكم الموحّد (سرعة محفوظة + كيبورد + ملء شاشة) في كل مشغل.
              if (_player != null)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 8,
                  child: DesktopVideoControls(player: _player!),
                ),
              if (_notice != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: AppColors.primaryDark.withOpacity(0.9), borderRadius: BorderRadius.circular(12)),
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
