import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'session_watermark.dart';

/// تسجيل الجلسة (ملف ٣ §4.2) — العقد اللي خط الإنتاج على ويندوز بيشتغل تحته.
///
/// الملف بيقول بالحرف: سجّل من مسار الوسائط نفسه، مش من الشاشة — الفريمات بعد
/// فك الترميز، والصوت بعد الخلط، وقبل ما يتعرضوا. عشان كده النافذة تفضل
/// مستثناة من التسجيل (WDA_EXCLUDEFROMCAPTURE) والتسجيل بيفضل شغال.
///
/// خط الإنتاج نفسه (Windows.Graphics.Capture للإطارات، Media Foundation
/// للترميز، WASAPI loopback للصوت، الخلط مع المايك، التوقيت، وكتابة الملف)
/// في `windows/runner/session_recorder.cpp` — وبيتبني ويتشغّل على ويندوز بس.
enum RecordingState { idle, starting, recording, stopping, done, failed }

class SessionRecording {
  final String sessionId;
  final String path;
  final Duration duration;
  final RecordingState state;
  final String? error;

  const SessionRecording({
    required this.sessionId,
    required this.path,
    required this.duration,
    required this.state,
    this.error,
  });
}

class SessionRecorder {
  static const MethodChannel _channel =
      MethodChannel('fahemt/session_recorder');

  static const EventChannel _events = EventChannel('fahemt/session_recorder/events');

  final String sessionId;
  final SessionWatermark watermark;

  SessionRecorder({required this.sessionId, required this.watermark});

  bool get supported => Platform.isWindows;

  Stream<Map<String, dynamic>> get events => _events
      .receiveBroadcastStream()
      .map((dynamic e) => Map<String, dynamic>.from(e as Map));

  /// يبدأ التسجيل على مسار ملف معروف. الصوت الداخلي دايمًا، والمايك اختياري.
  ///
  /// بترجع false لو المنصة مش ويندوز أو لو الـ pipeline رفض يبدأ — والجلسة
  /// بتكمل في الحالتين، مش بتتقفل.
  Future<bool> start({
    required String outputPath,
    bool withMicrophone = true,
  }) async {
    if (!supported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('start', <String, dynamic>{
        'sessionId': sessionId,
        'outputPath': outputPath,
        'withMicrophone': withMicrophone,
        // §4.3: العلامة المائية بتتحرق في الفريمات نفسها، والرقم الكامل
        // بيروح لسجل التصريح على السيرفر مش للملف.
        'watermarkName': watermark.viewerName,
        'watermarkMaskedPhone': watermark.maskedPhone,
        'watermarkPositions': SessionWatermark.positions
            .map((o) => <double>[o.dx, o.dy])
            .toList(),
        'watermarkMoveMs': SessionWatermark.moveEvery.inMilliseconds,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// يقفل الملف ويحرّره ويرجّع مساره. بيرجع null لو مفيش تسجيل شغال.
  Future<SessionRecording?> stop() async {
    if (!supported) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('stop');
      if (raw == null) return null;
      return SessionRecording(
        sessionId: sessionId,
        path: (raw['path'] as String?) ?? '',
        duration: Duration(milliseconds: (raw['durationMs'] as int?) ?? 0),
        state: RecordingState.done,
      );
    } on PlatformException catch (e) {
      return SessionRecording(
        sessionId: sessionId,
        path: '',
        duration: Duration.zero,
        state: RecordingState.failed,
        error: e.message,
      );
    } on MissingPluginException {
      return null;
    }
  }
}
