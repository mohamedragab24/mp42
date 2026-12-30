import 'dart:io' show File, Platform;
import '../widgets/smart_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../desktop/desktop_update_texts.dart';

import '../services/app_update_service.dart';
import '../services/update_downloader.dart';
import '../services/update_session.dart';
import '../services/update_verifier.dart';
import '../update/windows_updater.dart';

/// ألوان المنصة (نفس ألوان الموقع: أزرق سماوي + برتقالي).
class _C {
  static const primary = Color(0xFF28B5F6);
  static const primaryDark = Color(0xFF0E8FCB);
  static const accent = Color(0xFFFF6E42);
  static const ink = Color(0xFF14191F);
  static const muted = Color(0xFF6B7A86);
  static const bg = Color(0xFFF9FAFB);
  static const soft = Color(0xFFEEF4F6);
}

/// شاشة التحديث بملء الصفحة: صورة + عنوان + وصف + تنزيل (بإيقاف واستكمال) وتثبيت.
/// - إجباري: لا يوجد زر تخطي ولا رجوع.
/// - اختياري: زر «تخطي الآن».
///
/// التنزيل نفسه يجري في خدمة أمامية داخل أندرويد (UpdateDownloadService):
/// يحفظ عدد البايتات على القرص، يستكمل بـ HTTP Range، يكمل بعد إغلاق التطبيق،
/// ويعرض شريط تقدم في الإشعارات.
class AppUpdateScreen extends StatefulWidget {
  final AppUpdateInfo update;
  final VoidCallback? onSkip;

  /// يُستبدل في الاختبارات بنسخة وهمية.
  final UpdateDownloaderBase? downloader;

  const AppUpdateScreen({super.key, required this.update, this.onSkip, this.downloader});

  @override
  State<AppUpdateScreen> createState() => _AppUpdateScreenState();
}

class _AppUpdateScreenState extends State<AppUpdateScreen> {
  // ويندوز مالوش الخدمة الأصلية بتاعة أندرويد، فبنستخدم تنزيل Dart (WindowsUpdateDownloader).
  late final UpdateDownloaderBase _dl = widget.downloader ??
      (Platform.isWindows ? WindowsUpdateDownloader.instance : UpdateDownloader.instance);

  UpdateDownloadState _state = const UpdateDownloadState();
  Timer? _poll;
  bool _starting = false;
  bool _autoInstallTried = false;
  String? _error;
  String? _info;
  int _autoRetries = 0;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// يستعيد حالة تنزيل سابقة (متوقف/مكتمل/جارٍ) حتى لو التطبيق اتقفل وفتح تاني.
  Future<void> _restore() async {
    try {
      final s = await _dl.status();
      if (!mounted) return;
      if (s.status == UpdateDownloadStatus.idle) return;
      if (s.versionCode != 0 && s.versionCode != widget.update.versionCode) return;
      setState(() => _state = s);
      if (s.status == UpdateDownloadStatus.downloading) _startPolling();
      if (s.status == UpdateDownloadStatus.completed) _onCompleted();
    } catch (_) {
      // المنصة غير متاحة (اختبار/سطح مكتب): لا شيء نستعيده
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 700), (_) async {
      try {
        final s = await _dl.status();
        if (!mounted) return;
        final wasActive = _state.status;
        setState(() => _state = s);
        if (s.status == UpdateDownloadStatus.completed) {
          _poll?.cancel();
          if (wasActive != UpdateDownloadStatus.completed) _onCompleted();
        } else if (s.status == UpdateDownloadStatus.failed) {
          _poll?.cancel();
          // بدل ما المستخدم يدوس «استكمال» كل شوية: بنعيد المحاولة لوحدنا.
          _scheduleAutoRetry();
        } else if (!s.isActive) {
          _poll?.cancel();
        }
      } catch (_) {
        _poll?.cancel();
      }
    });
  }

  /// إعادة محاولة تلقائية بعد فشل التنزيل (٣ محاولات، كل واحدة بعد ٤ ثواني).
  /// بعد كده بنسيب الزرار للمستخدم ونوضّح سبب الفشل اللي رجع من الخدمة.
  void _scheduleAutoRetry() {
    if (!mounted || _autoRetries >= 3) {
      if (mounted && _state.status == UpdateDownloadStatus.failed) {
        setState(() => _error = _state.error == null || _state.error!.isEmpty
            ? 'التنزيل فشل ٣ مرات. اتأكد من الإنترنت وجرّب تاني.'
            : 'التنزيل فشل: ${_state.error}');
      }
      return;
    }
    _autoRetries++;
    final n = _autoRetries;
    setState(() => _info = 'التنزيل اتقطع — بنعيد المحاولة تلقائيًا ($n/3)...');
    Timer(const Duration(seconds: 4), () async {
      if (!mounted) return;
      try {
        final s = await _dl.resume();
        if (!mounted) return;
        setState(() {
          _state = s;
          _info = null;
        });
        if (s.status == UpdateDownloadStatus.downloading || s.status == UpdateDownloadStatus.paused) {
          _startPolling();
        } else if (s.status == UpdateDownloadStatus.completed) {
          _onCompleted();
        } else if (s.status == UpdateDownloadStatus.failed) {
          _scheduleAutoRetry();
        } else {
          // idle: الخدمة مش حاملة حاجة → نبدأ من الأول (والملف المحفوظ بيتكمل بـRange).
          await _start();
        }
      } catch (_) {
        if (mounted) _scheduleAutoRetry();
      }
    });
  }

  /// اكتمل التنزيل: بنتحقق من الحجم والبصمة قبل أي تثبيت، وبعدها بنفتح المثبّت.
  Future<void> _onCompleted() async {
    if (_autoInstallTried) return;
    _autoInstallTried = true;
    if (UpdateSession.isHandled(widget.update.versionCode)) return;
    final ok = await _verifyDownloaded();
    if (!ok || !mounted) return;
    _install();
  }

  /// التحقق من الملف المنزّل مقابل مستند التحديث (الحجم + sha256).
  /// لو مش مطابق: بنمسح الملف وبنرفض التثبيت.
  Future<bool> _verifyDownloaded() async {
    final path = _state.path;
    if (path == null || path.isEmpty) return false;
    final u = widget.update;
    final v = await UpdateVerifier.verify(
      path: path,
      expectedSize: u.apkSize,
      expectedSha256: u.sha256,
    );
    if (!v.ok) {
      // A-06: مستند بدون sha256 → منع التثبيت من غير ما نمسح الملف القديم.
      if (v.reason == 'missing-hash') {
        UpdateSession.markHandled(u.versionCode);
        if (mounted) {
          setState(() {
            _error = 'التحديث ده مش متحقق (مفيش بصمة ملف في مستند التحديث)، فمش هنثبّته. بلّغنا والمشكلة هتتصلح.';
          });
        }
        return false;
      }
      try {
        await File(path).delete();
      } catch (_) {}
      UpdateSession.markHandled(u.versionCode);
      if (mounted) {
        setState(() {
          _state = const UpdateDownloadState();
          _error = 'الملف المنزّل مش مطابق للتحديث (${v.reason}). اتمسح، ومش هنثبّت حاجة مش متأكدين منها. جرّب تنزّله تاني.';
        });
      }
      return false;
    }
    return true;
  }

  Future<void> _askNotificationPermission() async {
    // إشعار التقدم لا يظهر على أندرويد 13+ بدون إذن الإشعارات
    try {
      final st = await Permission.notification.status;
      if (!st.isGranted) await Permission.notification.request();
    } catch (_) {}
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    await _askNotificationPermission();
    try {
      final u = widget.update;

      final rawUrl = u.directUrl.isNotEmpty ? u.directUrl : await AppUpdateService.instance.downloadUrl(u.id);
      // حماية من روابط المانيفست المكسورة (`https://https://…`): بنظّفها قبل التنزيل.
      final url = sanitizeDownloadUrl(rawUrl);
      if (url.trim().isEmpty) {
        setState(() {
          _starting = false;
          _error = 'مفيش رابط تنزيل متاح للتحديث ده. جرّب «تحقق من التحديث» تاني.';
        });
        return;
      }

      // التنزيل جوه التطبيق على المنصتين: أندرويد عبر خدمة أصلية، وويندوز عبر Dart.
      final s = await _dl.start(
        url: url,
        versionCode: u.versionCode,
        versionName: u.versionName,
        total: u.apkSize,
        expectedSize: u.apkSize,
        expectedSha256: u.sha256,
      );
      if (!mounted) return;
      setState(() {
        _starting = false;
        _state = s;
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'تعذر بدء التنزيل. تأكد من الإنترنت ثم أعد المحاولة.';
      });
    }
  }

  Future<void> _pause() async {
    try {
      final s = await _dl.pause();
      if (!mounted) return;
      setState(() => _state = s);
      _startPolling(); // قد يستغرق ثانية ليقفل الاتصال ويحفظ العدد
    } catch (_) {}
  }

  Future<void> _resume() async {
    _autoRetries = 0;
    setState(() => _info = null);
    try {
      final s = await _dl.resume();
      if (!mounted) return;
      setState(() => _state = s);
      _startPolling();
    } catch (_) {}
  }

  Future<void> _cancel() async {
    try {
      final s = await _dl.cancel();
      _poll?.cancel();
      if (!mounted) return;
      setState(() => _state = s);
    } catch (_) {}
  }

  Future<void> _install() async {
    final path = _state.path;
    if (path == null || path.isEmpty) {
      setState(() => _error = 'ملف التحديث غير موجود. اضغط «تحديث الآن» لتنزيله من جديد.');
      return;
    }
    // منع حلقة التنزيل/التثبيت في نفس الجلسة: بعد أول محاولة مش بنعيدها لوحدنا.
    UpdateSession.markHandled(widget.update.versionCode);
    try {
      final r = await _dl.install(path);
      if (!mounted) return;
      if (r == 'needPermission') {
        setState(() => _error =
            'اسمح لفهمت بتثبيت التطبيقات من الشاشة اللي اتفتحت، ثم ارجع واضغط «تثبيت التحديث».');
      } else if (r == 'missing') {
        setState(() => _error = 'ملف التحديث غير موجود. اضغط «تحديث الآن» لتنزيله من جديد.');
      } else if (r == 'failed') {
        setState(() => _error = _state.error ??
            'الملف مش مطابق للتحديث فمش هنثبّته. اضغط «تحديث الآن» لتنزيله من جديد.');
      } else {
        setState(() => _error = null);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر بدء التثبيت. أعد المحاولة.');
    }
  }

  String _mb(num bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  String _size(int b) {
    if (b <= 0) return '';
    final mb = b / (1024 * 1024);
    return '${mb.toStringAsFixed(mb >= 100 ? 0 : 1)} ميجا';
  }

  String _statusText(AppUpdateInfo u) {
    final s = _state;
    final total = s.total > 0 ? s.total : u.apkSize;
    switch (s.status) {
      case UpdateDownloadStatus.downloading:
        if (total > 0) {
          return 'جارٍ التنزيل ${s.percent}% • ${_mb(s.bytes)} من ${_mb(total)} ميجا';
        }
        return 'جارٍ التنزيل • ${_mb(s.bytes)} ميجا';
      case UpdateDownloadStatus.paused:
        return 'متوقف مؤقتًا عند ${_mb(s.bytes)} ميجا • هيستكمل من نفس النقطة';
      case UpdateDownloadStatus.completed:
        // §7.6: نص واحد للمنصتين.
        return DesktopUpdateTexts.ready;
      case UpdateDownloadStatus.failed:
        return DesktopUpdateTexts.failed;
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.update;
    final mandatory = u.mandatory;
    final hasImage = u.imageUrl.isNotEmpty;
    final s = _state;
    final busy = _starting || s.status == UpdateDownloadStatus.downloading;
    final showBar = s.isActive || s.status == UpdateDownloadStatus.completed || _starting;

    return PopScope(
      canPop: !mandatory,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: _C.ink,
          body: SizedBox.expand(
            child: Stack(fit: StackFit.expand, children: [
              // الخلفية: صورة التحديث تملأ الصفحة كاملة (أو تدرّج بألوان المنصة لو لا توجد صورة)
              if (hasImage)
                SmartImage(u.imageUrl, fit: BoxFit.cover, placeholder: const ColoredBox(color: _C.ink), error: const _GradientBg())
              else
                const _GradientBg(),
              // تدرّج داكن أسفل الصفحة ليظهر النص بوضوح فوق أي صورة
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66000000), Color(0x00000000), Color(0xCC000000), Color(0xF2000000)],
                    stops: [0, .3, .62, 1],
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    // الأعلى: زر «تخطي» للاختياري فقط
                    SizedBox(
                      height: 48,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: mandatory
                            ? Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(color: _C.accent, borderRadius: BorderRadius.circular(99)),
                                child: const Text('تحديث إجباري',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12.5)),
                              )
                            : TextButton(
                                onPressed: busy ? null : widget.onSkip,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  backgroundColor: Colors.black38,
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                                ),
                                child: const Text('تخطي', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                              ),
                      ),
                    ),
                    const Spacer(),
                    Text(DesktopUpdateTexts.banner(u.versionName), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 13.5)),
                    const SizedBox(height: 6),
                    Text(u.title,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white, height: 1.3)),
                    const SizedBox(height: 6),
                    Text('الإصدار ${u.versionName}${_size(u.apkSize).isEmpty ? '' : ' • ${_size(u.apkSize)}'}',
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                    if (mandatory) ...[
                      const SizedBox(height: 12),
                      Text(DesktopUpdateTexts.forcedLine((u as dynamic).deadline?.toString()),
                          style: TextStyle(color: Color(0xFFFFB199), fontWeight: FontWeight.w800)),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 8),
                      Text(_info!, style: const TextStyle(color: Color(0xFFFFD9A0), fontWeight: FontWeight.w700)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: Color(0xFFFF8A8A), fontWeight: FontWeight.w700)),
                    ],
                    const SizedBox(height: 18),
                    if (showBar) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: s.status == UpdateDownloadStatus.completed
                              ? 1.0
                              : (s.total > 0 ? s.fraction : null),
                          minHeight: 10,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation(_C.primary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // A-12: مستند من غير apkSize → مفيش نسبة، فنعرض الحجم المتحمّل.
                      if (s.total <= 0 && s.status == UpdateDownloadStatus.downloading)
                        Text(DesktopUpdateTexts.downloading(s.bytes, u.apkSize),
                            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                      Text(_statusText(u), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                      if (s.status == UpdateDownloadStatus.downloading || s.status == UpdateDownloadStatus.paused) ...[
                        const SizedBox(height: 4),
                        const Text('التنزيل بيكمل في الخلفية ولو قفلت التطبيق، والتقدم بيبان في الإشعارات.',
                            style: TextStyle(color: Colors.white54, fontWeight: FontWeight.w600, fontSize: 12)),
                      ],
                      const SizedBox(height: 12),
                    ],
                    // سبب الفشل الحقيقي (رد السيرفر / انقطاع الشبكة) — من غيره المستخدم
                    // كان بيشوف «تعذر التنزيل» وبس ويدوس «استكمال» من غير ما يعرف ليه.
                    if (s.status == UpdateDownloadStatus.failed && (s.error ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(s.error!.trim(),
                          style: const TextStyle(color: Color(0xFFFFB199), fontWeight: FontWeight.w700, fontSize: 13)),
                    ],
                    ..._buttons(u),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// الأزرار حسب الحالة: تنزيل / إيقاف مؤقت / استكمال / تثبيت.
  List<Widget> _buttons(AppUpdateInfo u) {
    final s = _state;
    final primary = _primaryButton(u);
    if (s.status == UpdateDownloadStatus.downloading || s.status == UpdateDownloadStatus.paused) {
      return [
        primary,
        const SizedBox(height: 8),
        SizedBox(
          height: 44,
          child: TextButton.icon(
            onPressed: _cancel,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('إلغاء التنزيل', style: TextStyle(fontWeight: FontWeight.w800)),
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
          ),
        ),
      ];
    }
    return [primary];
  }

  Widget _primaryButton(AppUpdateInfo u) {
    final s = _state;
    late final IconData icon;
    late final String label;
    VoidCallback? onTap;

    if (_starting) {
      icon = Icons.downloading_rounded;
      label = 'جارٍ بدء التنزيل...';
    } else if (s.status == UpdateDownloadStatus.downloading) {
      icon = Icons.pause_circle_filled_rounded;
      label = 'إيقاف مؤقت';
      onTap = _pause;
    } else if (s.status == UpdateDownloadStatus.paused) {
      icon = Icons.play_circle_fill_rounded;
      label = 'استكمال التنزيل';
      onTap = _resume;
    } else if (s.status == UpdateDownloadStatus.completed) {
      icon = Icons.system_update_rounded;
      label = 'تثبيت التحديث';
      onTap = _install;
    } else if (s.status == UpdateDownloadStatus.failed) {
      // التنزيل فشل (مش متوقف مؤقتًا)، فالنص «إعادة المحاولة» مش «استكمال».
      icon = Icons.refresh_rounded;
      label = 'إعادة المحاولة';
      onTap = _resume;
    } else {
      icon = Icons.system_update_rounded;
      label = 'تحديث الآن';
      onTap = _start;
    }

    return SizedBox(
      height: 56,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        style: ElevatedButton.styleFrom(
          backgroundColor: _C.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: _C.primary.withOpacity(.5),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
    );
  }
}

/// خلفية بألوان المنصة عند عدم وجود صورة (لا حاجة لأي صورة داخل المشروع).
class _GradientBg extends StatelessWidget {
  const _GradientBg();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [_C.primary, _C.primaryDark],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
        ),
      );
}
