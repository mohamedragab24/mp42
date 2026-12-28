import 'dart:io' show Platform;

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

/// مشاركة الشاشة على ويندوز (W-24).
///
/// بلجن Agora على الموبايل بيستخدم startScreenCapture، لكن ويندوز بيستخدم
/// startScreenCaptureByDisplayId (شاشة) أو startScreenCaptureByWindowId (نافذة)
/// مع ScreenCaptureParameters. الملف ده بيلف الفرق ده في مكان واحد.
class DesktopScreenShare {
  DesktopScreenShare._();

  /// باراميترات ثابتة زي ما في الخطة: ١٩٢٠×١٠٨٠، ١٥ فريم، مؤشر الماوس، بدون windowFocus.
  static ScreenCaptureParameters get params => const ScreenCaptureParameters(
        dimensions: VideoDimensions(width: 1920, height: 1080),
        frameRate: 15,
        captureMouseCursor: true,
        windowFocus: false,
      );

  /// الشاشات والنوافذ المتاحة للمشاركة.
  static Future<List<ScreenCaptureSourceInfo>> sources(RtcEngine engine) async {
    if (!Platform.isWindows) return const [];
    return engine.getScreenCaptureSources(
      thumbSize: const SIZE(width: 160, height: 90),
      iconSize: const SIZE(width: 32, height: 32),
      includeScreen: true,
    );
  }

  /// يبدأ مشاركة مصدر معيّن: شاشة بالـdisplayId، ونافذة بالـwindowId.
  static Future<void> start(RtcEngine engine, ScreenCaptureSourceInfo source) async {
    final isWindow = source.type == ScreenCaptureSourceType.screencapturesourcetypeWindow;
    if (isWindow) {
      await engine.startScreenCaptureByWindowId(
        windowId: source.sourceId ?? 0,
        regionRect: const Rectangle(width: 0, height: 0, x: 0, y: 0),
        captureParams: params,
      );
    } else {
      final displayId = source.sourceDisplayId ?? source.sourceId ?? 0;
      await engine.startScreenCaptureByDisplayId(
        displayId: displayId,
        regionRect: const Rectangle(width: 0, height: 0, x: 0, y: 0),
        captureParams: params,
      );
    }
    // نشر الفيديو المشترك بدون الكاميرا + صوت النظام (loopback).
    await engine.updateChannelMediaOptions(const ChannelMediaOptions(
      publishScreenCaptureVideo: true,
      publishScreenCaptureAudio: true,
      publishCameraTrack: false,
    ));
    try {
      await engine.enableLoopbackRecording(enabled: true);
    } catch (_) {
      // بعض أجهزة ويندوز مش بتدعم تسجيل صوت النظام: الفيديو بيكمل عادي.
    }
  }

  /// إيقاف المشاركة ورجوع الكاميرا.
  static Future<void> stop(RtcEngine engine) async {
    try {
      await engine.stopScreenCapture();
    } catch (_) {}
    try {
      await engine.enableLoopbackRecording(enabled: false);
    } catch (_) {}
    await engine.updateChannelMediaOptions(const ChannelMediaOptions(
      publishScreenCaptureVideo: false,
      publishScreenCaptureAudio: false,
      publishCameraTrack: true,
    ));
  }

  /// اسم مقروء للمصدر في قائمة الاختيار.
  static String label(ScreenCaptureSourceInfo s) {
    final name = (s.sourceName ?? s.sourceTitle ?? '').toString().trim();
    final isWindow = s.type == ScreenCaptureSourceType.screencapturesourcetypeWindow;
    if (name.isNotEmpty) return isWindow ? 'نافذة: $name' : 'شاشة: $name';
    return isWindow ? 'نافذة ${s.sourceId}' : 'شاشة ${s.sourceDisplayId ?? s.sourceId}';
  }
}
