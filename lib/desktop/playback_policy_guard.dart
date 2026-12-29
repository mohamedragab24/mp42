import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/desktop_actions_service.dart';
import '../services/desktop_api_service.dart';
import '../theme/app_theme.dart';

/// صفحة تثبيت التطبيق على الموبايل (نفس مسار الويب في ملف ٣ §8).
const String kInstallPageUrl = 'https://www.fahemt.online/install';

/// سبب رفض التشغيل على سطح المكتب.
enum PlaybackBlock {
  none,

  /// المحتوى مفتوح على الموبايل والتابلت بس (مفتاح التشغيل مقفول).
  androidOnly,

  /// الكورس مش مشترى على الحساب ده.
  notEntitled,

  /// صلاحية الكورس خلصت.
  expired,

  /// الحساب مفتوح على جهاز تاني.
  deviceMismatch,
}

/// صلاحية الكورس على الحساب (DSK-04): المصدر السيرفر، مش Firestore محلي.
class CourseAccess {
  final bool owned;
  final bool lifetime;
  final int expiresAtMs;
  final int purchasedAtMs;

  const CourseAccess({
    required this.owned,
    this.lifetime = true,
    this.expiresAtMs = 0,
    this.purchasedAtMs = 0,
  });

  static const CourseAccess none = CourseAccess(owned: false);

  bool get expiring => owned && !lifetime && expiresAtMs > 0;

  bool get expired {
    if (!expiring) return false;
    return DateTime.now().millisecondsSinceEpoch >= expiresAtMs;
  }
}

/// نتيجة الحارس: إما تشغيل مسموح، أو سبب الرفض مع بيانات الصلاحية.
class PlaybackGuardResult {
  final PlaybackBlock block;
  final String message;
  final int expiresAtMs;

  const PlaybackGuardResult(this.block, {this.message = '', this.expiresAtMs = 0});

  static const PlaybackGuardResult allowed = PlaybackGuardResult(PlaybackBlock.none);

  bool get isAllowed => block == PlaybackBlock.none;
}

/// حارس التشغيل على سطح المكتب (ملف ٣ — DSK-03 و DSK-09).
///
/// - بيقرا حالة التشغيل من السيرفر لكل كورس أو مجموعة قبل ما يطلب ملف الفيديو،
///   وبيشغّل بس لو الحالة «أندرويد وويندوز».
/// - بيتنفّذ مرة واحدة عند فتح الشاشة، مش مع كل ثانية تشغيل.
/// - الصلاحية (expiresAt / lifetime) بتيجي من السيرفر؛ ولو السيرفر ما وفّرش
///   `getMyCourseAccess` بنرجع لـ`desktopCourse` + `getMyPurchasedCourseIds`.
class PlaybackPolicyGuard {
  PlaybackPolicyGuard._();

  /// سياسة «أندرويد فقط» على السيرفر.
  static const String androidOnlyPolicy = 'mobile_tablet';

  /// سياسة «أندرويد وويندوز».
  static const String desktopPolicy = 'mobile_tablet_desktop';

  /// هامش ٥٪ في مقارنة طول الفيديو (نفس نسبة ملف ٣).
  static const double lengthTolerance = 0.05;

  static final DesktopApiService _api = DesktopApiService();
  static final DesktopActionsService _actions = DesktopActionsService.instance;

  /// صلاحية الكورس: الدالة الجديدة الأول، وبعدين البديل.
  static Future<CourseAccess> courseAccess(String courseId) async {
    // 1) getMyCourseAccess — دالة السيرفر المطلوبة في DSK-04.
    try {
      final d = await _actions.call('getMyCourseAccess', {'courseId': courseId});
      final lifetime = d['lifetime'] == true;
      final exp = _asMs(d['expiresAt'] ?? d['expiresAtMs']);
      final bought = _asMs(d['purchasedAtMs'] ?? d['purchasedAt']);
      final owned = d['owned'] == true || lifetime || exp > 0 || bought > 0;
      return CourseAccess(owned: owned, lifetime: lifetime, expiresAtMs: exp, purchasedAtMs: bought);
    } catch (_) {
      // الدالة لسه مش منشورة على السيرفر: بنكمل بالبديل.
    }
    // 2) البديل: قايمة الكورسات المشتراة + بيانات الكورس.
    Set<String> purchased = <String>{};
    var known = false;
    try {
      purchased = await _actions.purchasedCourseIds();
      known = true;
    } catch (_) {}
    var exp = 0;
    try {
      final data = await _api.courseDetail(courseId);
      final course = (data['course'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      exp = _asMs(course['expiresAt'] ?? course['expiresAtMs']);
    } catch (_) {}
    if (!known) {
      // مقدرناش نعرف الصلاحية: بنسيب التشغيل يمشي (أوفلاين) والمنع بيجي من السيرفر.
      return CourseAccess(owned: true, lifetime: exp == 0, expiresAtMs: exp);
    }
    final owned = purchased.contains(courseId) || exp > 0;
    return CourseAccess(owned: owned, lifetime: exp == 0, expiresAtMs: exp);
  }

  /// حارس شاشة الكورس/المجموعة قبل طلب ملف الفيديو.
  ///
  /// [localExpiresAtMs] تاريخ الانتهاء المحفوظ مع التحميل (DSK-08) عشان المنع
  /// يشتغل حتى بدون إنترنت.
  static Future<PlaybackGuardResult> check({
    required String kind,
    required String id,
    int localExpiresAtMs = 0,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (localExpiresAtMs > 0 && now >= localExpiresAtMs) {
      return PlaybackGuardResult(PlaybackBlock.expired, expiresAtMs: localExpiresAtMs);
    }

    final policy = await _policyFor(kind: kind, id: id);
    if (policy == androidOnlyPolicy) {
      return const PlaybackGuardResult(
        PlaybackBlock.androidOnly,
        message: 'المحتوى ده متاح على تطبيق الموبايل والتابلت بس.',
      );
    }

    if (kind == 'course') {
      final access = await courseAccess(id);
      if (!access.owned) {
        return const PlaybackGuardResult(PlaybackBlock.notEntitled);
      }
      if (access.expired) {
        return PlaybackGuardResult(PlaybackBlock.expired, expiresAtMs: access.expiresAtMs);
      }
    }
    return PlaybackGuardResult.allowed;
  }

  /// حقل السيرفر اسمه `playback_policy` (جوه courses/{id} و istifhams/{id})،
  /// والتطبيق بيقراه بس — الكتابة على السيرفر.
  static String policyOf(Map<dynamic, dynamic> doc) {
    final raw = doc['playback_policy'] ?? doc['playbackPolicy'] ?? doc['playbackPolicyValue'];
    final v = (raw ?? desktopPolicy).toString().trim();
    return v.isEmpty ? desktopPolicy : v;
  }

  /// حالة التشغيل على السيرفر للكورس أو المجموعة أو الاستفهام (DSK-09).
  static Future<String> _policyFor({required String kind, required String id}) async {
    try {
      if (kind == 'group') {
        final data = await _api.groupDetail(id);
        final group = (data['group'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
        return policyOf(group);
      }
      if (kind == 'istifham') {
        final data = await _api.istifhamDetail(id);
        final ist = (data['istifham'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
        return policyOf(ist);
      }
      final data = await _api.courseDetail(id);
      final course = (data['course'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      return policyOf(course);
    } catch (_) {
      // فشل الشبكة: السيرفر بيفضل هو اللي بيرفض في getDesktopPlayback.
      return desktopPolicy;
    }
  }

  static int _asMs(dynamic v) {
    if (v is num) {
      if (v <= 0) return 0;
      // أرقام أقل من 100000000000 معناها ثواني مش مللي.
      return v < 100000000000 ? (v * 1000).round() : v.round();
    }
    if (v is String) {
      final n = int.tryParse(v);
      if (n != null && n > 0) return n < 100000000000 ? n * 1000 : n;
      final d = DateTime.tryParse(v);
      if (d != null) return d.millisecondsSinceEpoch;
    }
    return 0;
  }
}

/// شاشات الرفض ونصوصها (ملف ٣ — §8). النصوص هنا هي المنصوص عليها في الملف.
class DesktopRejectionScreen extends StatelessWidget {
  const DesktopRejectionScreen({
    super.key,
    required this.title,
    required this.body,
    this.primaryLabel,
    this.primaryHref,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.note,
  });

  final String title;
  final String body;
  final String? primaryLabel;
  final String? primaryHref;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final String? note;

  /// §8.1 — كورس «أندرويد فقط».
  static Widget androidOnlyCourse() => const DesktopRejectionScreen(
        title: 'المشاهدة الكاملة على الموبايل والتابلت',
        body: 'هذا المحتوى متاح على تطبيق فهمت للموبايل والتابلت فقط. '
            'يمكنك فتحه من تطبيق فهمت على الموبايل أو التابلت لمتابعة المشاهدة الكاملة.',
        primaryLabel: 'فتح صفحة التطبيق',
        primaryHref: kInstallPageUrl,
        secondaryLabel: 'رجوع',
      );

  /// §8.2 — استفهام «أندرويد فقط».
  static Widget androidOnlyIstifham() => const DesktopRejectionScreen(
        title: 'هذا الاستفهام على الموبايل والتابلت',
        body: 'هذا الاستفهام متاح على تطبيق فهمت للموبايل والتابلت فقط. '
            'يمكنك فتح الجلسة من تطبيق فهمت على الموبايل أو التابلت.',
        primaryLabel: 'فتح صفحة التطبيق',
        primaryHref: kInstallPageUrl,
      );

  /// §8.3 — جلسة مجموعة «أندرويد فقط».
  static Widget androidOnlyGroupSession() => const DesktopRejectionScreen(
        title: 'هذه الجلسة على الموبايل والتابلت',
        body: 'جلسات المجموعة هذه متاحة على تطبيق فهمت للموبايل والتابلت فقط. '
            'يمكنك فتح الجلسة من تطبيق فهمت على الموبايل أو التابلت.',
        primaryLabel: 'فتح صفحة التطبيق',
        primaryHref: kInstallPageUrl,
      );

  /// DSK-03/DSK-04 — الكورس مش مشترى أو انتهت صلاحيته.
  static Widget notEntitled({VoidCallback? onBuy, VoidCallback? onBack}) => DesktopRejectionScreen(
        title: 'الكورس مش متاح على الحساب ده',
        body: 'مفيش شراء ساري للكورس ده على حسابك. اشترى الكورس الأول عشان تشغّله على سطح المكتب.',
        primaryLabel: onBuy == null ? null : 'اشترى الكورس',
        onPrimary: onBuy,
        secondaryLabel: 'رجوع',
        onSecondary: onBack,
      );

  /// DSK-04 — شاشة «انتهت الصلاحية» بزر الشراء.
  static Widget expired({VoidCallback? onBuy, VoidCallback? onBack}) => DesktopRejectionScreen(
        title: 'انتهت صلاحية الكورس',
        body: 'صلاحية الكورس على حسابك خلصت. اشترى الكورس تاني عشان تشغّله من سطح المكتب.',
        primaryLabel: onBuy == null ? null : 'اشترى الكورس',
        onPrimary: onBuy,
        secondaryLabel: 'رجوع',
        onSecondary: onBack,
      );

  /// §9.3 — الحساب مربوط بجهاز تاني.
  static Widget deviceMismatch({String deviceName = '', String since = '', VoidCallback? onRequestChange, VoidCallback? onSignOut}) =>
      DesktopRejectionScreen(
        title: 'الحساب مربوط بجهاز آخر',
        body: 'حسابك مربوط باسم الجهاز${deviceName.trim().isEmpty ? '' : ' «${deviceName.trim()}»'}'
            '${since.trim().isEmpty ? '' : ' من تاريخ $since'}. '
            'إذا كان هذا الجهاز جديدًا، يمكنك إرسال طلب تغيير الجهاز وسنراجعه.',
        primaryLabel: onRequestChange == null ? null : 'طلب تغيير الجهاز',
        onPrimary: onRequestChange,
        secondaryLabel: onSignOut == null ? null : 'تسجيل الخروج',
        onSecondary: onSignOut,
      );

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Card(
          key: const ValueKey('desktop-rejection'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(Icons.phonelink_lock, size: 44, color: AppColors.primaryDark),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 19)),
                const SizedBox(height: 10),
                Text(body,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted, height: 1.7)),
                if (note != null) ...[
                  const SizedBox(height: 10),
                  Text(note!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                ],
                const SizedBox(height: 18),
                Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  if (primaryLabel != null)
                    FilledButton(
                      key: const ValueKey('desktop-rejection-primary'),
                      onPressed: onPrimary ?? (primaryHref == null ? null : () => _openHref(primaryHref!)),
                      child: Text(primaryLabel!),
                    ),
                  if (secondaryLabel != null)
                    OutlinedButton(
                      key: const ValueKey('desktop-rejection-secondary'),
                      onPressed: onSecondary ?? () => Navigator.of(context).maybePop(),
                      child: Text(secondaryLabel!),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> _openHref(String href) async {
    try {
      final uri = Uri.parse(href);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

/// §8.4 — ملاحظة «التسجيل غير متاح» في جلسة ممنوعة من التسجيل.
/// التحذير ده مش بيمنع الجلسة، وبيظهر للطرفين.
class DesktopRecordingUnavailableNote extends StatelessWidget {
  const DesktopRecordingUnavailableNote({super.key, this.compact = false});

  final bool compact;

  static const String text = 'التسجيل غير متاح في هذه الجلسة. وإذا حدث خلاف، فستمر مراجعة الشكوى من سجل الجلسة.';

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('desktop-recording-unavailable'),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 6 : 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD97706).withOpacity(0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.videocam_off_outlined, size: 16, color: Color(0xFFB45309)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.5)),
          ),
        ],
      ),
    );
  }
}
