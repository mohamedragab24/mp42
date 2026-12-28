import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/screen_protection_service.dart';
import '../widgets/moving_watermark.dart';
import '../theme/app_theme.dart';
import 'desktop_video_controls.dart';

/// سطح فيديو واحد لكل الشاشات على ويندوز (W-28):
/// مشغل + تحكم موحّد (سرعة/ملء شاشة/كيبورد) + العلامة المائية + شاشة خطأ موحّدة.
///
/// أي سطح جديد (درس، فيديو مجموعة، تسجيل جلسة، فيديو عمل) بيستخدم ده، وممنوع
/// يستخدم Video مباشرة عشان كل الشاشات تفضل بنفس الشكل.
class DesktopVideoSurface extends StatefulWidget {
  const DesktopVideoSurface({
    super.key,
    required this.kind,
    required this.title,
    required this.url,
    this.startAt,
    this.showWatermark = true,
    this.isLive = false,
    this.onClose,
    this.onRenew,
    this.onEnded,
  });

  /// course | group | recording | work
  final String kind;
  final String title;
  final String url;
  final Duration? startAt;
  final bool showWatermark;
  final bool isLive;
  final VoidCallback? onClose;

  /// بيتنادى لو الرابط محتاج تجديد (جلسات موقّعة).
  final Future<String?> Function()? onRenew;
  final VoidCallback? onEnded;

  @override
  State<DesktopVideoSurface> createState() => DesktopVideoSurfaceState();
}

class DesktopVideoSurfaceState extends State<DesktopVideoSurface> {
  Player? _player;
  VideoController? _controller;
  bool _loading = true;
  String? _error;
  bool _fullscreen = false;
  StreamSubscription<bool>? _completedSub;

  Player? get player => _player;
  final ScreenProtectionService _protect = ScreenProtectionService();

  @override
  void initState() {
    super.initState();
    // W-37: مفيش تصوير/تسجيل شاشة للمحتوى (ويندوز: WDA_EXCLUDEFROMCAPTURE).
    _protect.enable();
    _open();
  }

  @override
  void dispose() {
    _protect.disable();
    _completedSub?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.url.trim().isEmpty) throw Exception('مفيش رابط تشغيل.');
      final p = Player();
      final c = VideoController(p);
      await p.open(Media(widget.url), play: true);
      final start = widget.startAt;
      if (start != null && start.inSeconds > 0) {
        await p.seek(start);
      }
      if (!mounted) {
        await p.dispose();
        return;
      }
      _completedSub = p.stream.completed.listen((done) {
        if (done) widget.onEnded?.call();
      });
      setState(() {
        _player = p;
        _controller = c;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تشغيل الفيديو: $e';
      });
    }
  }

  /// تجديد الرابط مع الحفاظ على نفس الموضع (الجلسات الموقّعة بتخلص بعد دقايق).
  Future<void> renew(String url) async {
    final p = _player;
    if (p == null || url.isEmpty) return;
    final pos = p.state.position;
    try {
      await p.open(Media(url), play: true);
      await p.seek(pos);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = _player;
    return Scaffold(
      backgroundColor: const Color(0xFF1C1C1C),
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onClose ?? () => Navigator.of(context).maybePop(),
        ),
      ),
      body: Stack(children: [
        Positioned.fill(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: Colors.white))
              : _error != null
                  ? _errorView()
                  : Column(children: [
                      Expanded(
                        child: Stack(children: [
                          if (_controller != null)
                            Positioned.fill(
                              child: Video(
                                controller: _controller!,
                                controls: NoVideoControls,
                                fit: BoxFit.contain,
                              ),
                            ),
                          if (widget.showWatermark)
                            const Positioned.fill(child: MovingWatermark(extra: '', copies: 3)),
                        ]),
                      ),
                      if (p != null)
                        DesktopVideoControls(
                          player: p,
                          isLive: widget.isLive,
                          onFullscreen: _toggleFullscreen,
                        ),
                    ]),
        ),
      ]),
    );
  }

  void _toggleFullscreen() {
    setState(() => _fullscreen = !_fullscreen);
    // على ويندوز: ملء الشاشة = إخفاء شريط التطبيق. شاشة كاملة حقيقية محتاجة نافذة،
    // فبنستخدم وضع الشاشة الكاملة في Flutter (بدون شريط).
  }

  Widget _errorView() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, color: Colors.white70, size: 44),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
          ),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            OutlinedButton(
              onPressed: _open,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              child: const Text('حاول تاني'),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: widget.onClose ?? () => Navigator.of(context).maybePop(),
              child: const Text('رجوع', style: TextStyle(color: AppColors.paper)),
            ),
          ]),
        ]),
      );
}
