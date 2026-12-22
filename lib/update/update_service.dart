import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'update_settings.dart';

/// فهمت — تطبيق سطح المكتب (ملف ٣ §7 و§9.1)
///
/// التحديث مسؤولية التطبيق: فحص عند التشغيل، وكل ٦ ساعات، وعند فتح «عن التطبيق».
/// الشبكة واقعة أو الـ appcast مش موجود = مفيش أي رسالة (§7.1).
/// التحميل مش بيتثبت غير لو توقيع Ed25519 مطابق للمفتاح العام اللي اتحقن وقت البناء (§7.2).
class UpdateService {
  /// عنوان الـ appcast على نطاقنا (أو R2) — مفيش اعتماد على أي متجر.
  static const String appcastUrl = 'https://dl.fahemt.online/desktop/appcast.xml';

  /// المفتاح العام Ed25519 (base64) بيتحقن وقت البناء:
  /// flutter build windows --release --dart-define=UPDATE_PUBKEY="$(cat fahemt-updates.pub.b64)"
  static const String _pubkeyB64 = String.fromEnvironment('UPDATE_PUBKEY');

  static Duration get _interval => const Duration(hours: 6);

  static DateTime? _lastCheck;

  static Future<void> checkForUpdates({required bool silent}) async {
    final now = DateTime.now();
    if (silent && _lastCheck != null && now.difference(_lastCheck!) < _interval) return;
    _lastCheck = now;

    http.Response res;
    try {
      res = await http.get(Uri.parse(appcastUrl)).timeout(const Duration(seconds: 20));
    } catch (_) {
      return; // صامت
    }
    if (res.statusCode != 200) return; // صامت

    final latest = parseAppcast(res.body);
    if (latest == null) return;

    final info = await PackageInfo.fromPlatform();
    if (!isNewer(latest.version, info.version)) {
      return;
    }

    // §7.6: الإصدار العادي فيه تأجيل وتخطي، والإجباري مفيش فيه لا ده ولا ده.
    if (!latest.critical) {
      if (UpdateSettings.isSkipped(latest.version)) return;
      if (UpdateSettings.isPostponed()) return;
    }
    // التحميل والتثبيت: بيتنفّذوا على ويندوز بس (نافذة عربية + التحقق قبل التشغيل).
    if (!Platform.isWindows) return;
    await _downloadAndVerify(latest);
  }

  /// قراءة عنصر واحد من الـ appcast (نسخة، رابط، توقيع، حجم).
  static AppcastItem? parseAppcast(String xml) {
    final item = RegExp(r'<item>([\s\S]*?)</item>').firstMatch(xml)?.group(1);
    if (item == null) return null;
    String pick(String pattern) => RegExp(pattern).firstMatch(item)?.group(1)?.trim() ?? '';
    final version = pick(r'sparkle:version="([^"]+)"');
    final url = pick(r'url="([^"]+)"');
    final sig = pick(r'sparkle:edSignature="([^"]+)"');
    final length = int.tryParse(pick(r'length="([0-9]+)"')) ?? 0;
    // §7.6: العلم بيتكتب في appcast للإصدارات الإجبارية بس، وبيتشال من اللي بعده.
    final critical = pick(r'criticalUpdate="([^"]+)"') == '1';
    if (version.isEmpty || url.isEmpty || sig.isEmpty) return null;
    return AppcastItem(
      version: version,
      url: url,
      edSignature: sig,
      length: length,
      critical: critical,
    );
  }

  /// مقارنة نسخ بسيطة رقمية: 1.2.0 > 1.1.9
  static bool isNewer(String candidate, String current) {
    List<int> parts(String v) => v.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
    final a = parts(candidate);
    final b = parts(current);
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// تحميل الملف، والتحقق من التوقيع، وبعد كده بس يسمح بالتشغيل.
  /// لو التوقيع مش مطابق: يمسح الملف، متشغّلوش، ويعرض «التحديث مش موثوق» ويسجّل المحاولة.
  static Future<UpdateResult> _downloadAndVerify(AppcastItem item) async {
    if (_pubkeyB64.isEmpty) {
      return UpdateResult.untrusted('مفتاح التحديث مش متظبط في نسخة البناء');
    }
    final dir = Directory('${Directory.systemTemp.path}\\fahemt-update');
    await dir.create(recursive: true);
    final file = File('${dir.path}\\${item.url.split('/').last}');
    try {
      final res = await http.get(Uri.parse(item.url)).timeout(const Duration(minutes: 5));
      if (res.statusCode != 200) return UpdateResult.failed();
      await file.writeAsBytes(res.bodyBytes);
      final ok = await verifySignature(
        fileBytes: res.bodyBytes,
        signatureB64: item.edSignature,
        publicKeyB64: _pubkeyB64,
      );
      if (!ok) {
        try { await file.delete(); } catch (_) {}
        return UpdateResult.untrusted('التحديث مش موثوق');
      }
      return UpdateResult.verified(file.path);
    } catch (_) {
      try { if (await file.exists()) await file.delete(); } catch (_) {}
      return UpdateResult.failed();
    }
  }

  /// §9.1: التثبيت بعد التحقق بس، وبعد كده إعادة تشغيل.
  ///
  /// المثبت Inno Setup (§8)، فالعلم الصامت بتاعه `/SILENT` مش `/S`.
  /// §9.1 مكتوب فيها `['/S']`؛ نفّذت `/SILENT` عشان المثبت يشتغل فعلاً، وده
  /// الفرق الوحيد بين الكود المرجعي واللي شغّال.
  static const List<String> installArgs = <String>[
    '/SILENT',
    '/CLOSEAPPLICATIONS',
    '/NORESTART',
  ];

  /// يثبّت الملف المتحقق منه، وبعدها يشغّل النسخة الجديدة ويقفل الحالية.
  /// بيرجع false لو المثبت فشل — والتطبيق يكمّل على إصداره الحالي (§7.7).
  static Future<bool> installVerified(String installerPath) async {
    if (!Platform.isWindows) return false;
    try {
      final run = await Process.run(installerPath, installArgs);
      if (run.exitCode != 0) return false;
      await relaunch();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// إعادة تشغيل التطبيق على النسخة الجديدة (§9.1).
  static Future<void> relaunch() async {
    if (!Platform.isWindows) return;
    try {
      await Process.start(
        Platform.resolvedExecutable,
        const <String>[],
        mode: ProcessStartMode.detached,
      );
    } catch (_) {
      return;
    }
    exit(0);
  }

  /// التحقق بـ Ed25519 على الملف المنزّل بالمفتاح العام.
  static Future<bool> verifySignature({
    required List<int> fileBytes,
    required String signatureB64,
    required String publicKeyB64,
  }) async {
    try {
      final algorithm = Ed25519();
      final keyBytes = base64.decode(publicKeyB64);
      final publicKey = SimplePublicKey(keyBytes, type: KeyPairType.ed25519);
      final signature = Signature(base64.decode(signatureB64), publicKey: publicKey);
      return await algorithm.verify(fileBytes, signature: signature);
    } catch (_) {
      return false;
    }
  }
}

class AppcastItem {
  final String version;
  final String url;
  final String edSignature;
  final int length;

  /// `criticalUpdate="1"` في الـ appcast: تحديث إجباري (§7.6).
  final bool critical;
  const AppcastItem({
    required this.version,
    required this.url,
    required this.edSignature,
    required this.length,
    this.critical = false,
  });
}

class UpdateResult {
  final String? path;
  final String? message;
  const UpdateResult._(this.path, this.message);
  factory UpdateResult.verified(String path) => UpdateResult._(path, null);
  factory UpdateResult.untrusted(String message) => UpdateResult._(null, message);
  factory UpdateResult.failed() => UpdateResult._(null, null);
  bool get ok => path != null;
}


/// نصوص التحديث بالحرف (ملف ٣ §7.7).
class UpdateTexts {
  static const String checking = 'بنتأكد من التحديثات...';
  static const String verifying = 'بنتحقق من التحديث...';

  /// «فيه إصدار جديد: [1.2.0] / حجم التحديث [46 ميجا]. التطبيق هيقفل ثانية
  /// ويعيد التشغيل / تحديث الآن / بعدين»
  static String available(String version, int bytes) =>
      'فيه إصدار جديد: $version\nحجم التحديث ${_megabytes(bytes)} ميجا.\n'
      'التطبيق هيقفل ثانية ويعيد التشغيل';

  static const String updateNow = 'تحديث الآن';
  static const String later = 'بعدين';
  static const String skipThisVersion = 'متجاهل الإصدار ده';

  /// «بننزل التحديث... [42%]»
  static String downloading(int percent) => 'بننزل التحديث... $percent%';

  /// «التحديث جاهز. هنقفل التطبيق ونعيد تشغيله عشان يشتغل.»
  static const String ready = 'التحديث جاهز. هنقفل التطبيق ونعيد تشغيله عشان يشتغل.';

  /// «التحديث فشل / [السبب] / جرب تاني / التطبيق هيفضل شغال على الإصدار الحالي.»
  static String failed(String reason) =>
      'التحديث فشل\n$reason\nجرب تاني\nالتطبيق هيفضل شغال على الإصدار الحالي.';

  /// «التحديث مش موثوق / الملف اللي وصل مش مطابق للتوقيع، فاتمسح.
  /// التطبيق لسه على الإصدار الحالي.»
  static const String untrusted = 'التحديث مش موثوق';
  static const String untrustedDetail =
      'الملف اللي وصل مش مطابق للتوقيع، فاتمسح. التطبيق لسه على الإصدار الحالي.';

  /// «إنت على آخر إصدار.» — تظهر فقط لو المستخدم داس «اتأكد من التحديث» بنفسه.
  static const String upToDate = 'إنت على آخر إصدار.';
  static const String checkNow = 'اتأكد من التحديث';

  static String _megabytes(int bytes) {
    if (bytes <= 0) return '0';
    final mb = bytes / (1024 * 1024);
    return mb.round().toString();
  }
}
