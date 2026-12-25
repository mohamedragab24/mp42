import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import '../services/player_prefs.dart';
import '../theme/app_theme.dart';

/// تحكم موحّد للمشغل على كل أسطح ويندوز (W-27).
///
/// تشغيل/إيقاف، شريط تقدم، الوقت الحالي والكلي، الصوت، قائمة سرعة، ملء الشاشة،
/// واختصارات كيبورد: مسافة = تشغيل/إيقاف، يمين/شمال = ٥ ثواني، فوق/تحت = الصوت، F = ملء الشاشة.
class DesktopVideoControls extends StatefulWidget {
  const DesktopVideoControls({
    super.key,
    required this.player,
    this.isLive = false,
    this.onFullscreen,
  });

  final Player player;
  final bool isLive;
  final VoidCallback? onFullscreen;

  @override
  State<DesktopVideoControls> createState() => _DesktopVideoControlsState();
}

class _DesktopVideoControlsState extends State<DesktopVideoControls> {
  final _focus = FocusNode();
  double _speed = PlayerPrefs.defaultSpeed;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _restoreSpeed();
    // media_kit مابيديش ستريم واحد لكل الحالة، فبنقرا player.state كل ٣٠٠ مللي.
    _tick = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _restoreSpeed() async {
    final s = await PlayerPrefs.speed();
    _speed = s;
    try {
      await widget.player.setRate(s);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _changeSpeed(double v) async {
    setState(() => _speed = v);
    try {
      await widget.player.setRate(v);
    } catch (_) {}
    await PlayerPrefs.setSpeed(v);
  }

  Future<void> _seekBy(int seconds) async {
    final p = widget.player.state.position;
    final target = p + Duration(seconds: seconds);
    try {
      await widget.player.seek(target < Duration.zero ? Duration.zero : target);
    } catch (_) {}
  }

  Future<void> _volumeBy(double delta) async {
    final v = (widget.player.state.volume + delta).clamp(0.0, 100.0);
    try {
      await widget.player.setVolume(v);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      widget.player.playOrPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _volumeBy(5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _volumeBy(-5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyF) {
      widget.onFullscreen?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Builder(
        builder: (context) {
          final st = widget.player.state;
          final total = st.duration;
          final pos = st.position;
          final double max = total.inMilliseconds > 0 ? total.inMilliseconds.toDouble() : 1.0;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                IconButton(
                  onPressed: () => widget.player.playOrPause(),
                  icon: Icon(st.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                  tooltip: st.playing ? 'إيقاف مؤقت' : 'تشغيل',
                ),
                if (!widget.isLive)
                  Text(_fmt(pos), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: pos.inMilliseconds.toDouble().clamp(0.0, max),
                    max: max,
                    onChanged: widget.isLive
                        ? null
                        : (v) => widget.player.seek(Duration(milliseconds: v.round())),
                  ),
                ),
                if (!widget.isLive)
                  Text(_fmt(total), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
              Row(children: [
                const Icon(Icons.volume_up_outlined, color: Colors.white70, size: 18),
                SizedBox(
                  width: 110,
                  child: Slider(
                    value: st.volume.clamp(0, 100).toDouble(),
                    max: 100,
                    onChanged: (v) => widget.player.setVolume(v),
                  ),
                ),
                const Spacer(),
                PopupMenuButton<double>(
                  tooltip: 'سرعة التشغيل',
                  initialValue: _speed,
                  onSelected: _changeSpeed,
                  itemBuilder: (ctx) => [
                    for (final s in PlayerPrefs.speeds)
                      PopupMenuItem<double>(
                        value: s,
                        child: Row(children: [
                          if ((s - _speed).abs() < 0.001)
                            const Icon(Icons.check, size: 16, color: AppColors.primaryDark)
                          else
                            const SizedBox(width: 16),
                          const SizedBox(width: 6),
                          Text('×${s == s.roundToDouble() ? s.toInt() : s}'),
                        ]),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text('×${_speed == _speed.roundToDouble() ? _speed.toInt() : _speed}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
                ),
                IconButton(
                  onPressed: widget.onFullscreen,
                  icon: const Icon(Icons.fullscreen, color: Colors.white),
                  tooltip: 'ملء الشاشة (F)',
                ),
              ]),
            ]),
          );
        },
      ),
    );
  }
}
