import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';

/// A-13: نبضة مشاهدة كل ٣٠ ثانية أثناء تشغيل الدرس.
///
/// السيرفر (`lessonHeartbeat`) هو اللي بيجمع الثواني ويحسب نسبة المشاهدة،
/// والتطبيق بيبعت الموضع والسرعة بس. النبضة بتقف لما الفيديو يقف أو التطبيق
/// يروح للخلفية، وبترجع لما يرجع.
class WatchService {
  WatchService._();

  static final WatchService instance = WatchService._();

  Timer? _t;
  String? _courseId;
  String? _lessonId;
  String? _sessionId;
  double _rate = 1;
  int Function()? _position;
  bool _playing = false;

  bool get running => _t != null;

  void start({
    required String courseId,
    required String lessonId,
    required String sessionId,
    required int Function() position,
    required double rate,
    required bool playing,
  }) {
    _courseId = courseId;
    _lessonId = lessonId;
    _sessionId = sessionId;
    _position = position;
    _rate = rate;
    _playing = playing;
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 30), (_) => _pulse());
  }

  void setPlaying(bool v) => _playing = v;

  void setRate(double v) => _rate = v;

  void stop() {
    _t?.cancel();
    _t = null;
  }

  Future<void> _pulse() async {
    if (!_playing || _courseId == null || _lessonId == null || _position == null) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('lessonHeartbeat').call<Map<String, dynamic>>({
        'courseId': _courseId,
        'lessonId': _lessonId,
        'sessionId': _sessionId,
        'positionSeconds': _position!(),
        'playbackRate': _rate,
      });
    } catch (_) {
      // الشبكة وقعت؟ النبضة اللي بعدها بتحاول تاني — مفيش أي أثر للمستخدم.
    }
  }
}
