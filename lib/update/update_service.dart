import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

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
    if (version.isEmpty || url.isEmpty || sig.isEmpty) return null;
    return AppcastItem(version: version, url: url, edSignature: sig, length: length);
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
  const AppcastItem({required this.version, required this.url, required this.edSignature, required this.length});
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
