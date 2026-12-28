import 'dart:convert' show latin1;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';

/// نتيجة التحقق من ملف التحديث قبل التثبيت.
class UpdateVerifyResult {
  final bool ok;
  final String? reason;
  final String actualSha256;

  const UpdateVerifyResult(this.ok, {this.reason, this.actualSha256 = ''});
}

/// التحقق من ملف التحديث المنزّل قبل تشغيله/تثبيته:
/// الحجم الأول، وبعد كده sha256 لو مستند التحديث فيه بصمة.
/// لو المستند مفيهوش sha256 (مستندات قديمة) بنتحقق من الحجم بس.
class UpdateVerifier {
  UpdateVerifier._();

  static Future<String> sha256OfFile(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  }

  /// معماريات الـAPK نفسها (من أسماء الملفات جوّه الـzip: lib/<abi>/...).
  /// أسماء الملفات في الـzip متخزّنة كنص عادي، فبنقرأ الملف في قطع ونبحث عن
  /// «lib/arm64-v8a/» مثلًا — من غير ما نفكّ ضغط الـAPK كله.
  static const List<String> abiDirs = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

  static Future<Set<String>> apkAbis(String path) async {
    final found = <String>{};
    final f = File(path);
    final raf = await f.open();
    try {
      const chunk = 4 * 1024 * 1024;
      var pos = 0;
      var carry = '';
      while (true) {
        await raf.setPosition(pos);
        final bytes = await raf.read(chunk);
        if (bytes.isEmpty) break;
        final text = carry + latin1.decode(bytes, allowInvalid: true);
        for (final abi in abiDirs) {
          if (text.contains('lib/$abi/')) found.add(abi);
        }
        // آخر ٣٢ حرف بنشيلهم للقطعة اللي بعدها عشان اسم مقسوم بين قطعتين ما يضيعش.
        carry = text.length > 32 ? text.substring(text.length - 32) : text;
        pos += bytes.length;
        if (found.length == abiDirs.length) break;
      }
    } catch (_) {
      return found;
    } finally {
      await raf.close();
    }
    return found;
  }

  /// معماريات الجهاز (بترتيب الأفضلية) — على غير أندرويد بترجع فاضية.
  static Future<List<String>> deviceAbis() async {
    if (!Platform.isAndroid) return const [];
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      return a.supportedAbis.map((e) => e.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<UpdateVerifyResult> verify({
    required String path,
    int expectedSize = 0,
    String expectedSha256 = '',
    bool checkArch = true,
  }) async {
    try {
      final f = File(path);
      if (!await f.exists()) {
        return const UpdateVerifyResult(false, reason: 'ملف التحديث مش موجود');
      }
      if (expectedSize > 0) {
        final len = await f.length();
        if (len != expectedSize) {
          return UpdateVerifyResult(
            false,
            reason: 'حجم الملف مش مطابق (${len} بدل $expectedSize بايت)',
          );
        }
      }
      // المعمارية قبل التثبيت: جهاز 32-bit ماينزّلش/يثبّتش ملف arm64 (فشل تثبيت
      // متكرر كل فتح). بنتأكد إن الـAPK فيه مكتبات معمارية الجهاز نفسها.
      if (checkArch && Platform.isAndroid) {
        final device = await deviceAbis();
        if (device.isNotEmpty) {
          final inApk = await apkAbis(path);
          final ok = device.any(inApk.contains);
          if (!ok) {
            final dev = device.first;
            final have = inApk.isEmpty ? 'مفيش مكتبات' : inApk.join('، ');
            return UpdateVerifyResult(
              false,
              reason: 'الملف المنزّل مش لمعمارية جهازك ($dev). اللي جوّه: $have',
            );
          }
        }
      }
      final want = expectedSha256.trim().toLowerCase().replaceFirst('sha256:', '');
      // A-06: مستند تحديث من غير بصمة = تثبيت غير متحقق. بنرفض بدل ما نثبّت
      // أي ملف (التثبيت بيحصل بصلاحية REQUEST_INSTALL_PACKAGES).
      if (want.isEmpty) {
        // أندرويد: ممنوع تثبيت ملف من غير بصمة. ويندوز: التثبيت بيعدي على
        // فحص التوقيع الأصلي (W-11) فبنقبل مستند قديم من غير بصمة.
        if (Platform.isAndroid) {
          return const UpdateVerifyResult(false, reason: 'missing-hash');
        }
        return const UpdateVerifyResult(true);
      }
      final got = await sha256OfFile(path);
      if (got.toLowerCase() != want) {
        return UpdateVerifyResult(false, reason: 'بصمة الملف (sha256) مش مطابقة', actualSha256: got);
      }
      return UpdateVerifyResult(true, actualSha256: got);
    } catch (e) {
      return UpdateVerifyResult(false, reason: 'تعذر التحقق من الملف: $e');
    }
  }
}
