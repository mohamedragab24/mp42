import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class ScreenProtectionService {
  static const MethodChannel _channel =
      MethodChannel('masar_app/screen_protection');
  static const MethodChannel _audioChannel =
      MethodChannel('masar_app/audio_protection');

  /// W-37: قناة ويندوز الأصلية — بتتنادى SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)
  /// على نافذة التطبيق (windows/runner/flutter_window.cpp بيسجّلها وقت البناء).
  static const MethodChannel _winChannel =
      MethodChannel('fahemt/screen_protection');
  int _winHolders = 0;

  Future<void> _winEnable() async {
    _winHolders++;
    if (_winHolders > 1) return;
    try { await _winChannel.invokeMethod<bool>('enable'); } catch (_) {}
  }

  Future<void> _winDisable() async {
    if (_winHolders > 0) _winHolders--;
    if (_winHolders > 0) return;
    try { await _winChannel.invokeMethod<bool>('disable'); } catch (_) {}
  }

  Future<void> _blockAudio() async {
    try { await _audioChannel.invokeMethod('blockAudioCapture'); } catch (_) {}
  }

  final StreamController<bool> _blockContentController =
      StreamController<bool>.broadcast();

  Stream<bool> get shouldBlockContent => _blockContentController.stream;

  Future<void> init() async {
    if (Platform.isWindows) {
      await _winEnable();
      _blockContentController.add(false);
      return;
    }
    try {
      await _channel.invokeMethod('enable');
      await _blockAudio();
      _blockContentController.add(false);
    } catch (_) {
      _blockContentController.add(false);
    }
  }

  Future<void> dispose() async {
    if (Platform.isWindows) {
      await _winDisable();
      await _blockContentController.close();
      return;
    }
    try {
      await _channel.invokeMethod('disable');
    } catch (_) {}

    await _blockContentController.close();
  }

  Future<void> enable() async {
    if (Platform.isWindows) {
      await _winEnable();
      _blockContentController.add(false);
      return;
    }
    try {
      await _channel.invokeMethod('enable');
      await _blockAudio();
      _blockContentController.add(false);
    } catch (_) {}
  }

  Future<void> disable() async {
    if (Platform.isWindows) {
      await _winDisable();
      _blockContentController.add(false);
      return;
    }
    try {
      await _channel.invokeMethod('disable');
      _blockContentController.add(false);
    } catch (_) {}
  }
}
