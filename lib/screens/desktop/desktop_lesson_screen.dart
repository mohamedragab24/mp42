// مشغل الدرس على سطح المكتب (ويندوز): بياخد رابط تشغيل موقّع من السيرفر
// (getDesktopPlayback) وبيجدده كل دقيقة (renewDesktopPlayback)، وبيقفل الجلسة
// لما الشاشة تتقفل. العلامة المائية باسم الطالب ورقمه التعريفي بتتعرض فوق الفيديو.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import '../../desktop/desktop_video_controls.dart';
import '../../desktop/playback_policy_guard.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../services/auth_state.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/download_service.dart';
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
  Player? _watchPlayer;
  Duration _lastWatchPosition = Duration.zero;
  String _sessionId = '';
  String _deviceId = '';
  String _title = '';
  bool _loading = true;
  String? _error;
  String? _notice;
  /// W-40: تشغيل من الملف المحلي (أوفالين) بدل رابط السيرفر.
  bool _offline = false;
  bool _downloading = false;
  double _downloadProgress = 0;
  String _remoteUrl = '';

  /// DSK-09/DSK-03: سبب رفض التشغيل لو الحارس رفض قبل أي طلب لملف الفيديو.
  PlaybackBlock? _blocked;

  /// W-46: ملاحظات الدرس (بتتحفظ على السيرفر) + ملف الترجمة المؤقت.
  List<Map<String, dynamic>> _notes = const [];
  File? _captionFile;
  bool _captionsOn = false;

  /// سقف مساحة التحميلات على الجهاز (٥ جيجا).
  static const int _maxBytes = 5 * 1024 * 1024 * 1024;

  String get _downloadKey => widget.kind == 'group'
      ? DownloadService.keyForGroup(widget.courseId, widget.lessonId)
      : DownloadService.keyForCourse(widget.courseId, widget.lessonId);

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
      DownloadItem? saved;
      try {
        saved = await DownloadService.instance.find(AuthState.uid.value, _downloadKey);
      } catch (_) {}
      // DSK-09/DSK-03: الحارس بيتنفّذ مرة واحدة عند فتح الشاشة وقبل طلب ملف
      // الفيديو — سياسة التشغيل من السيرفر + الصلاحية (ولو التحميل منتهي محليًا).
      final guard = await PlaybackPolicyGuard.check(
        kind: widget.kind,
        id: widget.courseId,
        localExpiresAtMs: saved?.expiresAtMs ?? 0,
      );
      if (!guard.isAllowed) {
        if (guard.block == PlaybackBlock.expired && saved != null) {
          try {
            await DownloadService.instance.delete(AuthState.uid.value, _downloadKey);
          } catch (_) {}
        }
        if (!mounted) return;
        setState(() {
          _loading = false;
          _blocked = guard.block;
        });
        return;
      }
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
      _remoteUrl = url;
      // W-40: لو الدرس منزّل على الجهاز، بنشغّله من الملف المحلي (أوفالين).
      String playUrl = url;
      var offline = false;
      try {
        if (saved != null) {
          // DSK-02: الملف مخزّن مشفّر — بنفكّه لنسخة مؤقتة وقت التشغيل بس.
          final playable = await DownloadService.instance.openForPlayback(AuthState.uid.value, _downloadKey);
          playUrl = playable.path;
          offline = true;
        }
      } catch (_) {
        // التحميل تالف أو مش بيتفك على الجهاز ده: بنكمل من رابط السيرفر.
        offline = false;
      }
      final player = Player();
      final video = VideoController(player);
      await player.open(Media(playUrl), play: true);
      _offline = offline;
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

      unawaited(_loadNotes());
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
    _watchPlayer = player;
    _lastWatchPosition = player.state.position;
    // DSK-07: دفعة كل ١٨٠ ثانية (٣ دقايق) — والباقي بيتبعت عند الخروج.
    _progressTimer = Timer.periodic(const Duration(seconds: 180), (_) => _flushWatchTime());
    _doneSub = player.stream.completed.listen((done) {
      if (done && !_reportedDone) _reportCompleted();
    });
  }

  /// D-12: دفعات مشاهدة فشلت (النت قطع) بتتحفظ هنا وتتبعت مع النداء اللي بعده،
  /// فالثواني اللي اتشافت فعلاً مش بتضيع.
  final List<Map<String, dynamic>> _pendingPulses = [];
  bool _sendingPulses = false;

  /// DSK-07: بتبعت الثواني اللي اتشافت فعلاً من آخر إرسال (١..١٨٠ لكل نداء)،
  /// وبتتنادى كل ١٨٠ ثانية وعند الخروج عشان مفيش ثواني تضيع.
  void _flushWatchTime() {
    final player = _watchPlayer;
    if (player == null) return;
    if (!player.state.playing) {
      _lastWatchPosition = player.state.position;
      return;
    }
    final now = player.state.position;
    var delta = (now - _lastWatchPosition).inSeconds;
    _lastWatchPosition = now;
    if (delta > 180) delta = 180; // حد السيرفر لكل نداء
    if (delta > 0) {
      _pendingPulses.add({
        'seconds': delta,
        'positionSeconds': now.inSeconds,
        'playbackRate': player.state.rate,
        'sessionId': _sessionId,
        'playing': true,
      });
    }
    unawaited(_drainPulses());
    // SHR-22/23: تسجيل الاستخدام (بث/تنزيل) بالسيرفر لنفس الدرس.
    if (widget.kind == 'course' && delta > 0) {
      DesktopActionsService.instance
          .call('reportLessonUsage', {
            'courseId': widget.courseId,
            'lessonId': widget.lessonId,
            'mode': _offline ? 'download' : 'stream',
            'watchedSeconds': delta,
          })
          .catchError((_) => <String, dynamic>{});
    }
  }

  /// D-12: بيبعت الدفعات المتراكمة بالترتيب، وأول دفعة تفشل بتفضل في الطابور
  /// مع اللي بعدها لحد ما النت يرجع.
  Future<void> _drainPulses() async {
    if (_sendingPulses || _pendingPulses.isEmpty) return;
    _sendingPulses = true;
    try {
      while (_pendingPulses.isNotEmpty) {
        final pulse = _pendingPulses.first;
        try {
          await DesktopActionsService.instance.reportWatchTime(
            courseId: widget.courseId,
            lessonId: widget.lessonId,
            seconds: (pulse['seconds'] as num).toInt(),
            positionSeconds: (pulse['positionSeconds'] as num).toInt(),
            playbackRate: (pulse['playbackRate'] as num?)?.toDouble() ?? 1.0,
            sessionId: (pulse['sessionId'] ?? '').toString(),
            playing: pulse['playing'] == true,
          );
          _pendingPulses.removeAt(0);
        } catch (_) {
          break; // النت لسه قاطع: نسيب الطابور زي ما هو للنداء اللي بعده
        }
      }
    } finally {
      _sendingPulses = false;
    }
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

  /// W-40: تنزيل الدرس للمشاهدة أوفالين (بسقف ٥ جيجا لكل التحميلات).
  Future<void> _download() async {
    final url = _remoteUrl;
    if (url.isEmpty || _downloading) return;
    final uid = AuthState.uid.value;
    if (uid.isEmpty) return;
    try {
      final existing = await DownloadService.instance.list(uid);
      final used = existing.fold<int>(0, (a, b) => a + b.sizeBytes);
      if (used >= _maxBytes) {
        if (!mounted) return;
        await _showSpaceDialog(existing);
        return;
      }
    } catch (_) {}

    setState(() {
      _downloading = true;
      _downloadProgress = 0;
    });
    try {
      // DSK-08: بنحفظ تاريخ انتهاء الصلاحية مع التحميل عشان يتمسح لوحده بعدها.
      var expiresAtMs = 0;
      if (widget.kind == 'course') {
        try {
          expiresAtMs = (await PlaybackPolicyGuard.courseAccess(widget.courseId)).expiresAtMs;
        } catch (_) {}
      }
      await DownloadService.instance.download(
        uid: uid,
        key: _downloadKey,
        kind: widget.kind == 'group' ? 'group' : 'course',
        refId: widget.courseId,
        title: _title.isEmpty ? 'درس' : _title,
        url: url,
        expiresAtMs: expiresAtMs,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (!mounted) return;
      setState(() => _downloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اتنزّل. هيتشغّل من الجهاز حتى بدون إنترنت.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذّر التنزيل: ${e is Exception ? e.toString().replaceFirst('Exception: ', '') : e}')),
      );
    }
  }

  Future<void> _showSpaceDialog(List<DownloadItem> items) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مساحة التحميلات امتلأت'),
        content: const Text('وصلت للحد الأقصى (٥ جيجا). امسح تحميل قديم الأول عشان تنزّل الدرس ده.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              for (final it in items) {
                try {
                  await DownloadService.instance.delete(AuthState.uid.value, it.key);
                } catch (_) {}
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('اتمسحت التحميلات القديمة. اضغط «نزّل» تاني.')),
                );
              }
            },
            child: const Text('امسح كل التحميلات'),
          ),
        ],
      ),
    );
  }

  /// W-46: ملاحظات الدرس من getCourseAnnotations.
  Future<void> _loadNotes() async {
    try {
      final data = await _api.call('getCourseAnnotations', {
        'courseId': widget.courseId,
        'lessonId': widget.lessonId,
      });
      final raw = data['annotations'] ?? data['items'];
      if (raw is List && mounted) {
        setState(() => _notes = raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList());
      }
    } catch (_) {}
  }

  Future<void> _saveNotes(List<Map<String, dynamic>> notes) async {
    try {
      await _api.call('saveCourseAnnotations', {
        'courseId': widget.courseId,
        'lessonId': widget.lessonId,
        'annotations': notes,
      });
      if (mounted) setState(() => _notes = notes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذّر حفظ الملاحظة: ${e is DesktopApiException ? e.message : e}')),
      );
    }
  }

  Future<void> _addNote() async {
    final player = _player;
    if (player == null) return;
    final at = player.state.position.inSeconds;
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ملاحظة عند ${_mmss(at)}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'الملاحظة'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.isEmpty) return;
    await _saveNotes([
      ..._notes,
      {'atSeconds': at, 'text': text},
    ]);
  }

  String _mmss(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  Future<void> _showNotes() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF15181B),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Expanded(
                  child: Text('ملاحظاتي', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
                TextButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await _addNote();
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('أضف ملاحظة'),
                ),
              ]),
              if (_notes.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('مفيش ملاحظات على الدرس ده.', style: TextStyle(color: Colors.white70)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: _notes.map((n) {
                      final at = int.tryParse('${n['atSeconds'] ?? n['at'] ?? 0}') ?? 0;
                      final text = (n['text'] ?? n['note'] ?? '').toString();
                      return ListTile(
                        dense: true,
                        leading: Text(_mmss(at), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        title: Text(text, style: const TextStyle(color: Colors.white)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.white54),
                          onPressed: () async {
                            final next = _notes.where((x) => !identical(x, n)).toList();
                            await _saveNotes(next);
                            setSheet(() {});
                          },
                        ),
                        onTap: () {
                          _player?.seek(Duration(seconds: at));
                          Navigator.of(ctx).pop();
                        },
                      );
                    }).toList(),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  /// W-46: الترجمة — getLessonCaptions ثم ملف SRT مؤقت على المشغل.
  Future<void> _toggleCaptions() async {
    final player = _player;
    if (player == null) return;
    if (_captionsOn) {
      await player.setSubtitleTrack(SubtitleTrack.no());
      setState(() => _captionsOn = false);
      return;
    }
    try {
      final data = await _api.call('getLessonCaptions', {
        'courseId': widget.courseId,
        'lessonId': widget.lessonId,
      });
      final raw = (data['captions'] ?? data['items'] ?? data['cues']) as List?;
      if (raw == null || raw.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('مفيش ترجمة متاحة للدرس ده.')),
        );
        return;
      }
      final srt = StringBuffer();
      for (var i = 0; i < raw.length; i++) {
        final c = raw[i] is Map ? (raw[i] as Map) : const {};
        final start = _srtTime(c['start'] ?? c['startMs'] ?? c['from']);
        final end = _srtTime(c['end'] ?? c['endMs'] ?? c['to']);
        srt.writeln('${i + 1}');
        srt.writeln('$start --> $end');
        srt.writeln((c['text'] ?? c['caption'] ?? '').toString());
        srt.writeln();
      }
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/fahemt-captions-${widget.lessonId}.srt');
      await f.writeAsString(srt.toString(), flush: true);
      _captionFile = f;
      await player.setSubtitleTrack(SubtitleTrack.uri(f.path, title: 'العربية'));
      if (mounted) setState(() => _captionsOn = true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذّر تحميل الترجمة: ${e is DesktopApiException ? e.message : e}')),
      );
    }
  }

  /// ثواني أو مللي ثواني → HH:MM:SS,mmm
  String _srtTime(dynamic v) {
    var ms = 0;
    if (v is num) {
      ms = v < 100000 ? (v * 1000).round() : v.round();
    } else {
      final s = v?.toString() ?? '';
      final parts = s.split(':');
      if (parts.length == 3) {
        final sec = double.tryParse(parts[2]) ?? 0;
        ms = ((int.tryParse(parts[0]) ?? 0) * 3600 + (int.tryParse(parts[1]) ?? 0) * 60) * 1000 + (sec * 1000).round();
      } else {
        ms = ((double.tryParse(s) ?? 0) * 1000).round();
      }
    }
    final h = ms ~/ 3600000;
    final m = (ms % 3600000) ~/ 60000;
    final sec = (ms % 60000) ~/ 1000;
    final milli = ms % 1000;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:'
        '${sec.toString().padLeft(2, '0')},${milli.toString().padLeft(3, '0')}';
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
    try {
      _captionFile?.deleteSync();
    } catch (_) {}
    // DSK-07: بنبعت آخر دفعة مشاهدة قبل ما الشاشة تقفل.
    _flushWatchTime();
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

  /// شاشات الرفض المنصوص عليها في ملف ٣ (§8 وDSK-03/DSK-04).
  Widget _rejection(PlaybackBlock block) {
    switch (block) {
      case PlaybackBlock.androidOnly:
        return DesktopRejectionScreen.androidOnlyCourse();
      case PlaybackBlock.notEntitled:
        return DesktopRejectionScreen.notEntitled(
          onBuy: () => context.pop(),
          onBack: () => context.pop(),
        );
      case PlaybackBlock.expired:
        return DesktopRejectionScreen.expired(
          onBuy: () => context.pop(),
          onBack: () => context.pop(),
        );
      case PlaybackBlock.deviceMismatch:
        return DesktopRejectionScreen.deviceMismatch(onSignOut: () => context.pop());
      case PlaybackBlock.none:
        return const SizedBox.shrink();
    }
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
        actions: [
          if (_player != null)
            IconButton(
              key: const ValueKey('desktop-lesson-notes'),
              tooltip: 'ملاحظاتي',
              onPressed: _showNotes,
              icon: const Icon(Icons.sticky_note_2_outlined),
            ),
          if (_player != null && widget.kind != 'group')
            IconButton(
              key: const ValueKey('desktop-lesson-captions'),
              tooltip: _captionsOn ? 'إخفاء الترجمة' : 'الترجمة',
              onPressed: _toggleCaptions,
              icon: Icon(_captionsOn ? Icons.subtitles : Icons.subtitles_off_outlined),
            ),
          if (_downloading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(value: _downloadProgress > 0 ? _downloadProgress : null, color: Colors.white),
                ),
              ),
            )
          else
            IconButton(
              key: const ValueKey('desktop-lesson-download'),
              tooltip: _offline ? 'منزّل على الجهاز' : 'نزّل للمشاهدة أوفالين',
              onPressed: _offline ? null : _download,
              icon: Icon(_offline ? Icons.download_done : Icons.download_outlined),
            ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator(color: Colors.white));
          }
          if (_blocked != null) {
            return _rejection(_blocked!);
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
              if (_offline)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.offline_pin, color: Colors.white, size: 14),
                      SizedBox(width: 5),
                      Text('أوفالين', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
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
