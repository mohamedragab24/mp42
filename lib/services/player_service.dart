import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'certificate_service.dart';

/// جلسة تشغيل مصغّرة على مستوى التطبيق.
///
/// عند مغادرة شاشة الدرس وهو يعمل، تنتقل ملكية الـ controller هنا بدل إتلافه،
/// فيستمر الصوت ويظهر «المشغل المصغّر» فوق كل الشاشات. الضغط على شريط المشغل
/// يعيد فتح شاشة الدرس التي تتبنّى الـ controller نفسه بدون إعادة تحميل.
class PlayerService extends ChangeNotifier with WidgetsBindingObserver {
  PlayerService._();
  static final PlayerService instance = PlayerService._();

  /// AND-09: المشغّل المصغّر بيكمّل الصوت وعدّاد المشاهدة، والعدّاد بيقف لما التطبيق
  /// يروح للخلفية ويرجع لما يرجع للمقدمة (AppLifecycleState).
  Timer? _watchTimer;
  String _watchSessionId = '';
  bool _foreground = true;

  VideoPlayerController? controller;
  String courseId = '';
  String lessonId = '';
  String title = '';
  bool active = false;

  /// شاشة الدرس تستدعيها عند التصغير. ملكية الـ controller تنتقل للخدمة.
  void minimize({
    required VideoPlayerController controller,
    required String courseId,
    required String lessonId,
    required String title,
  }) {
    close();
    this.controller = controller;
    this.courseId = courseId;
    this.lessonId = lessonId;
    this.title = title;
    active = true;
    _watchSessionId = 'mini-${DateTime.now().microsecondsSinceEpoch}';
    WidgetsBinding.instance.addObserver(this);
    _startWatch();
    notifyListeners();
  }

  void _startWatch() {
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(seconds: 30), (_) => _reportWatch());
  }

  void _stopWatch() {
    _watchTimer?.cancel();
    _watchTimer = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _reportWatch() {
    final c = controller;
    if (c == null || !c.value.isInitialized || !_foreground || courseId.isEmpty) return;
    CertificateService.instance
        .reportWatchSession(
          courseId: courseId,
          lessonId: lessonId,
          positionSeconds: c.value.position.inSeconds,
          playbackRate: c.value.playbackSpeed,
          sessionId: _watchSessionId,
          playing: c.value.isPlaying,
        )
        .catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && active) _startWatch();
    notifyListeners();
  }

  /// شاشة الدرس تستدعيها عند إعادة الفتح لتسترد الـ controller نفسه.
  VideoPlayerController? adopt(String courseId, String lessonId) {
    if (!active || this.courseId != courseId || this.lessonId != lessonId) return null;
    _stopWatch();
    final c = controller;
    controller = null;
    active = false;
    title = '';
    this.courseId = '';
    this.lessonId = '';
    notifyListeners();
    return c;
  }

  void togglePlay() {
    final c = controller;
    if (c == null) return;
    c.value.isPlaying ? c.pause() : c.play();
    notifyListeners();
  }

  Future<void> seekBy(int seconds) async {
    final c = controller;
    if (c == null || !c.value.isInitialized) return;
    final target = c.value.position + Duration(seconds: seconds);
    final max = c.value.duration;
    await c.seekTo(target < Duration.zero ? Duration.zero : (target > max ? max : target));
    notifyListeners();
  }

  /// إيقاف نهائي وإتلاف الـ controller (زر الإغلاق ×).
  void close() {
    _stopWatch();
    final c = controller;
    controller = null;
    active = false;
    courseId = '';
    lessonId = '';
    title = '';
    notifyListeners();
    c?.dispose();
  }
}
