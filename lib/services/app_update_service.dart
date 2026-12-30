import 'dart:io' show Platform;
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'api_functions.dart';
import 'firebase_bootstrap.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// تحديث متاح للتطبيق (من مجموعة appUpdates في Firestore).
class AppUpdateInfo {
  final String id;
  final String versionName;
  final int versionCode;
  final String title;
  final String description;
  final bool mandatory;
  final int apkSize;
  final String imageUrl;
  /// رابط تنزيل مباشر (من GitHub Releases). لو فاضي يُطلب الرابط من دالة المنصة.
  final String directUrl;
  /// بصمة الملف (sha256) من مستند التحديث — بنتحقق منها قبل التثبيت.
  final String sha256;

  const AppUpdateInfo({
    required this.id,
    required this.versionName,
    required this.versionCode,
    required this.title,
    required this.description,
    required this.mandatory,
    required this.apkSize,
    this.imageUrl = '',
    this.directUrl = '',
    this.sha256 = '',
  });
}

/// تنظيف رابط التنزيل قبل استخدامه.
/// المانيفست على R2 خرج مرة بروابط `https://https://…`، فالتنزيل كان بيفشل فورًا
/// (host اسمه «https») والتطبيق كان بيقعد يقول للمستخدم «استكمال التنزيل» للأبد.
/// بنشيل أي تكرار للسكيم في الأول، وبنضيف https لو الرابط ناقصه سكيم.
String sanitizeDownloadUrl(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return s;
  final scheme = RegExp(r'^(https?://)', caseSensitive: false);
  final wasHttp = s.toLowerCase().startsWith('http://');
  var guard = 0;
  while (scheme.hasMatch(s) && guard++ < 10) {
    s = s.replaceFirst(scheme, '');
  }
  if (s.isEmpty) return '';
  // مسار فيه «//» في أوله بعد شيل السكيم (ناتج عن التكرار) بيتشال
  while (s.startsWith('//')) {
    s = s.substring(2);
  }
  return (wasHttp ? 'http://' : 'https://') + s;
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  /// يرجّع التحديث المتاح (أو null). إذا فاتك تحديث إجباري وسيط يُعامل التحديث كإجباري.
  /// فحص يدوي من زر «تحقق من التحديث»: بيصفّر سبب الفشل ويرجّع نفس نتيجة check().
  Future<AppUpdateInfo?> checkNow() async {
    lastError = null;
    return check();
  }

  /// فحص مجموعة appUpdates بس (من غير GitHub) — يُستخدم بعد جاهزية Firebase
  /// لو الفحص الأول ما لقاش تحديث.
  Future<AppUpdateInfo?> checkAppUpdatesOnly() async {
    try {
      return await _checkFirestore().timeout(const Duration(seconds: 8), onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  /// W-09 / A-18: قراءة مانيفست التحديث من الدومين بتاعنا.
  /// حقول المانيفست: versionName, versionCode, url, sha256, size, notes, critical, mandatory.
  Future<AppUpdateInfo?> _checkManifest(String url, String platform) async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return null;
      final m = Map<String, dynamic>.from(decoded);
      final code = int.tryParse('${m['versionCode'] ?? ''}'.trim()) ?? 0;
      var link = (m['url'] ?? '').toString().trim();
      var sha = (m['sha256'] ?? '').toString().replaceFirst('sha256:', '').trim().toLowerCase();
      var size = int.tryParse('${m['size'] ?? 0}'.trim()) ?? 0;
      final apks = m['apks'];
      if (apks is Map) {
        // نسخة لكل معمارية: بناخد ملف معمارية الجهاز بس، ولو مفيش مفتاح ليها
        // (جهاز 32-bit والمانيفست فيه arm64 بس) بنتخطى التحديث تمامًا.
        final entry = pickApkEntry(apks, await deviceAbis());
        if (entry == null) {
          debugPrint('manifest: no apk for this device abi (${await deviceAbis()})');
          return null;
        }
        link = entryUrl(entry);
        sha = entrySha(entry);
        size = entrySize(entry);
      }
      link = sanitizeDownloadUrl(link);
      if (code <= 0 || link.isEmpty) return null;

      final info = await PackageInfo.fromPlatform();
      final current = normalizeVersionCode(int.tryParse(info.buildNumber) ?? 0);
      // W-10: المقارنة بالرقم المطبَّع، مش بالرقم الخام (ويندوز ١١٣٧ مقابل ١٣٧ في المانيفست).
      if (normalizeVersionCode(code) <= current) return null;

      final name = (m['versionName'] ?? '').toString().trim();
      final notes = (m['notes'] ?? '').toString().trim();
      return AppUpdateInfo(
        id: 'manifest-$platform-$code',
        versionName: name.isEmpty ? '1.1.$code' : name,
        versionCode: code,
        title: 'تحديث جديد متاح',
        description: notes.isEmpty ? 'نسخة جديدة من التطبيق جاهزة. اضغط تحديث لتنزيلها وتثبيتها.' : notes,
        // critical في المانيفست معناها تحديث إجباري (زي §7.6 في ملف سطح المكتب).
        mandatory: m['mandatory'] == true || m['critical'] == true,
        apkSize: size,
        directUrl: link,
        sha256: sha,
      );
    } catch (_) {
      return null;
    }
  }


  /// 32/64-bit: مستند التحديث بيحط خريطة `apks` (زي {arm64: {...}, armeabi-v7a: {...}})
  /// بدل لينك واحد. بنختار مدخل معمارية الجهاز، ولو المستند مفيهوش مفتاح لمعماريتنا
  /// بنرجّع null — يعني «مفيش تحديث لجهازك» بدل ما ننزّل ملف arm64 على جهاز 32-bit
  /// (اللي كان بيفشل تثبيت كل مرة).
  static const Map<String, List<String>> abiKeys = {
    'arm64-v8a': ['arm64', 'arm64-v8a'],
    'armeabi-v7a': ['armeabi-v7a', 'armeabi-v7a-vfpv3', 'arm'],
    'x86_64': ['x86_64', 'x64'],
    'x86': ['x86', 'x86-32'],
  };

  /// مدخل الـapk المناسب للجهاز من خريطة `apks`، أو null لو مفيش مفتاح لمعماريتنا.
  static Map? pickApkEntry(Map apks, List<String> deviceAbis) {
    for (final abi in deviceAbis) {
      for (final key in abiKeys[abi] ?? [abi]) {
        final entry = apks[key];
        if (entry is Map) return entry;
      }
    }
    // مفتاح واحد بس اسمه universal بيشتغل على الكل.
    final universal = apks['universal'];
    if (universal is Map) return universal;
    return null;
  }

  static String entryUrl(Map e) =>
      (e['url'] ?? e['downloadUrl'] ?? '').toString().trim();
  static String entrySha(Map e) =>
      (e['sha256'] ?? '').toString().replaceFirst('sha256:', '').trim().toLowerCase();
  static int entrySize(Map e) => int.tryParse('${e['size'] ?? e['apkSize'] ?? 0}'.trim()) ?? 0;

  /// يختار الأعلى إصدارًا بين المصادر (بعد تطبيع الرقم — W-10).
  static AppUpdateInfo? best(List<AppUpdateInfo?> all) {
    AppUpdateInfo? chosen;
    for (final c in all) {
      if (c == null) continue;
      if (chosen == null) {
        chosen = c;
        continue;
      }
      final a = normalizeVersionCode(c.versionCode);
      final b = normalizeVersionCode(chosen.versionCode);
      if (a > b || (a == b && c.mandatory && !chosen.mandatory)) chosen = c;
    }
    return chosen;
  }

  Future<AppUpdateInfo?> check() async {
    final isWindows = Platform.isWindows;
    final platform = isWindows ? 'windows' : 'android';
    // ترتيب المصادر (طلب محمد ٢٥ ديسمبر): مستند Firestore الأول لأنه بيتكتب من
    // البناء نفسه فمفيش خطر نسخة قديمة، بعده مانيفست R2، بعده /api/app/manifest،
    // وأخيرًا GitHub (أندرويد بس). كل مصدر بيرجّع null لو النسخة مساوية أو أقدم
    // من التطبيق، فبنكمّل للمصدر اللي بعده بدل ما نقفل على «مفيش تحديث» بسبب
    // مانيفست قديم.
    // فحص Firestore محتاج Firebase جاهز. التطبيق بيهيّئ Firebase في الخلفية عشان مايتأخرش
    // الفتح، فلو الفحص سبق التهيئة كان بيفشل بـ[core/no-app] ويسجّل خطأ مش حقيقي.
    if (!FirebaseBootstrap.instance.ready.value) {
      await FirebaseBootstrap.instance.waitUntilReady(timeout: const Duration(seconds: 10));
    }
    final fs = await _checkFirestore().timeout(const Duration(seconds: 8), onTimeout: () => null);
    if (fs != null) return fs;
    // بديل ١: مانيفست R2 (W-09).
    final manifest = await _checkManifest(isWindows ? windowsManifestUrl : androidManifestUrl, platform)
        .timeout(const Duration(seconds: 12), onTimeout: () => null);
    if (manifest != null) return manifest;
    // بديل ٢: نفس المانيفست من السيرفر (لو R2 وقع).
    final viaApi = await _checkManifest(manifestApiUrl(windows: isWindows), platform)
        .timeout(const Duration(seconds: 12), onTimeout: () => null);
    if (viaApi != null) return viaApi;
    // بديل ٣: إصدارات GitHub (أندرويد).
    return _checkGithub().timeout(const Duration(seconds: 15), onTimeout: () => null);
  }

  /// الترقيم الحالي في الـ CI: versionCode = 3000 + رقم التشغيل (3067 مثلًا).
  /// الأرقام الأقدم كانت بإزاحة split (1000/2000/3000 + رقم البناء) فنحوّلها لرقم البناء.
  static int normalizeVersionCode(int code) {
    if (code >= 3000) return code;
    if (code >= 1000 && code ~/ 1000 <= 4) return code % 1000;
    return code;
  }

  /// كل نسخنا تُنشر Pre-release لحد ما المستخدم يأكد التثبيت، فلو اعتمدنا على
  /// /releases/latest مش هنشوف أي بناء جديد. نقرأ قائمة الـ releases ونختار
  /// أعلى build-N فيه ملف APK، ونحسب versionCode = 3000 + N.
  // A-07: البناءات التجريبية (pre-release) مش بتظهر لكل الناس؛ القناة التجريبية
  // بتتفعّل من الإعدادات للمختبرين بس (SharedPreferences: beta_channel).
  static const bool kIncludePrereleases = false;

  static Future<bool> _betaChannel() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getBool('beta_channel') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// آخر سبب فشل في الفحص (بيتعرض في «تحقق من التحديث» بدل ما الفشل يضيع في اللوج).
  static String? lastError;
  /// الأسماء الجديدة للأصول: fahemt-<abi>-release.apk.
  /// بنجرّب القديمة app-<abi>-release.apk كاحتياطي عشان أي إصدار قديم يفضل يلاقي التحديث.
  static const String kUniversalAsset = 'fahemt-universal-release.apk';
  static const String kLegacyUniversalAsset = 'app-universal-release.apk';

  /// كل إصداراتنا ليها نفس created_at (الـ workflow بيثبتها)، فترتيب الـ API بيحط الأحدث
  /// في آخر الصفحة. بـ per_page=15 كان البناء الجديد يقع برّه الصفحة بعد 15 إصدار
  /// فيختار التطبيق بناءً أقدم. بنقرأ 100 إصدار ونختار الأعلى رقمًا، فمفيش سقف عملي.
  static const _ghReleases =
      'https://api.github.com/repos/mohamedragab24/mp42/releases?per_page=100';

  /// W-09 / W-53 / A-18: مكان واحد لروابط مانيفست التحديث.
  /// لو الدومين أو المسار اتغيّر، بيتغيّر هنا وبس (سطر واحد لكل منصة).
  static const String manifestBase = 'https://fahmny-r2.mohamedragabewiess.workers.dev';
  static const String windowsManifestUrl = '$manifestBase/desktop/latest.json';
  static const String androidManifestUrl = '$manifestBase/android/latest.json';

  /// بديل جاهز لو R2 اتعطل: نفس شكل المانيفست من السيرفر.
  static const String manifestApiBase = 'https://www.fahemt.online/api/app/manifest';
  static String manifestApiUrl({required bool windows}) =>
      '$manifestApiBase?platform=${windows ? 'windows' : 'android'}';

  /// فحص نسخ GitHub: أعلى build-N فيه ملف APK. رقم الإصدار = 3000 + N (نفس قاعدة الـ CI).
  Future<AppUpdateInfo?> _checkGithub() async {
    // ويندوز مالوش ملفات APK على GitHub، وقناة تحديثه هي مستند appUpdates
    // (platform: windows) اللي فيه رابط المثبّت. من غير الحاجز ده كان فحص GitHub
    // بيرجّع نسخة أندرويد قديمة كأنها تحديث لويندوز.
    if (Platform.isWindows) return null;
    try {
      final info = await PackageInfo.fromPlatform();
      final current = normalizeVersionCode(int.tryParse(info.buildNumber) ?? 0);
      final res = await http
          .get(Uri.parse(_ghReleases), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        lastError = 'GitHub رد ${res.statusCode}';
        return null;
      }
      final list = jsonDecode(res.body);
      if (list is! List) return null;

      final abis = await _abis();
      // الأفضلية لملف معمارية الجهاز (app-arm64-v8a-release.apk مثلًا)، ولو مش موجود
      // نرجع لملف universal اللي بيشتغل على كل الأجهزة.
      final wanted = <String>[
        for (final a in abis) 'fahemt-$a-release.apk',
        kUniversalAsset,
        for (final a in abis) 'app-$a-release.apk',
        kLegacyUniversalAsset,
      ];

      final beta = kIncludePrereleases || await _betaChannel();
      Map? bestAsset;
      Map? bestRel;
      var bestN = 0;
      for (final raw in list.whereType<Map>()) {
        if (raw['draft'] == true) continue;
        if (raw['prerelease'] == true && !beta) continue;
        final tag = (raw['tag_name'] ?? '').toString();
        final m = RegExp(r'^build-(\d+)$').firstMatch(tag);
        if (m == null) continue;
        final n = int.parse(m.group(1)!);
        if (n <= bestN) continue;
        final assets = (raw['assets'] as List? ?? const []).whereType<Map>().toList();
        Map? pick;
        for (final name in wanted) {
          for (final a in assets) {
            if ((a['name'] ?? '').toString() == name) {
              pick = a;
              break;
            }
          }
          if (pick != null) break;
        }
        if (pick == null) continue;
        bestN = n;
        bestAsset = pick;
        bestRel = raw;
      }
      if (bestAsset == null || bestRel == null) return null;

      final code = 3000 + bestN;
      if (code <= current) return null;
      final url = (bestAsset['browser_download_url'] ?? '').toString();
      if (url.isEmpty) return null;
      final name = (bestRel['name'] ?? '').toString().trim();
      return AppUpdateInfo(
        id: 'gh-build-$bestN',
        versionName: '1.1.$bestN',
        versionCode: code,
        title: 'تحديث جديد',
        description: name.isNotEmpty
            ? name
            : 'نسخة جديدة من التطبيق جاهزة. اضغط تحديث لتنزيلها وتثبيتها.',
        mandatory: false,
        apkSize: (bestAsset['size'] as num?)?.toInt() ?? 0,
        directUrl: url,
        sha256: (bestAsset['digest'] ?? '').toString().replaceFirst('sha256:', '').trim().toLowerCase(),
      );
    } catch (e) {
      lastError = 'تعذر الوصول لـGitHub: $e';
      debugPrint('AppUpdateService._checkGithub failed: $e');
      return null;
    }
  }

  Future<AppUpdateInfo?> _checkFirestore() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = normalizeVersionCode(int.tryParse(info.buildNumber) ?? 0);
      final myPlatform = Platform.isWindows ? 'windows' : 'android';
      // بدون where+orderBy معًا حتى لا نحتاج فهرسًا مركبًا.
      // ويندوز: بنقرا مستندات منصته من الاستعلام نفسه بدل ما نقرا أعلى ١٥ مستند
      // لكل المنصات ونفلتر بعدين — لأن أرقام أندرويد (٣٠٠٠+) أعلى من ويندوز
      // (١٠٠٠+)، فمستند ويندوز كان ممكن يقع بره أعلى ١٥ ومايتشافش خالص.
      final snap = myPlatform == 'windows'
          ? await FirebaseFirestore.instance
              .collection('appUpdates')
              .where('platform', isEqualTo: 'windows')
              .limit(30)
              .get()
          : await FirebaseFirestore.instance
              .collection('appUpdates')
              .orderBy('versionCode', descending: true)
              .limit(15)
              .get();
      // رقم الإصدار قد يُخزَّن كنص أو رقم من لوحة التحكم — نقبل الاثنين بدل أن يفشل الفحص بصمت
      int codeOf(Map<String, dynamic> m) =>
          normalizeVersionCode(int.tryParse((m['versionCode'] ?? '0').toString().trim()) ?? 0);
      bool isActive(Map<String, dynamic> m) => m['active'] != false && m['active']?.toString() != 'false';
      // قناة التحديث: مستند لكل منصة. أي مستند قديم من غير حقل platform
      // كان أندرويد (كل اللي اتنشر قبل الفصل كان أندرويد)، فبيتحسب أندرويد بس.
      String platformOf(Map<String, dynamic> m) {
        final v = (m['platform'] ?? '').toString().trim().toLowerCase();
        return v.isEmpty ? 'android' : v;
      }
      final myAbis = myPlatform == 'android' ? await deviceAbis() : const <String>[];
      // مستند أندرويد فيه خريطة apks: لازم يكون فيه ملف لمعمارية الجهاز، وإلا المستند
      // ده مالوش تحديث لينا (جهاز 32-bit ومفيش armeabi-v7a) — يتخطى بدل تنزيل ملف غلط.
      bool hasOurApk(Map<String, dynamic> m) {
        final apks = m['apks'];
        if (apks is! Map) return true;
        return pickApkEntry(apks, myAbis) != null;
      }

      final newer = snap.docs
          .where((d) => isActive(d.data()))
          .where((d) => platformOf(d.data()) == myPlatform)
          .where((d) => hasOurApk(d.data()))
          .where((d) => codeOf(d.data()) > current)
          .toList()
        // استعلام ويندوز من غير orderBy، فالترتيب بيتم هنا.
        ..sort((a, b) => codeOf(b.data()).compareTo(codeOf(a.data())));
      if (newer.isEmpty) return null;
      final top = newer.first.data();
      // حجم النسخة المناسبة لمعمارية هذا الجهاز (لو الأدمن رفع نسخة لكل معمارية)
      // ويندوز بيخزّن installerSize، وأندرويد apkSize — بنقبل الاتنين.
      var size = int.tryParse((top['apkSize'] ?? top['installerSize'] ?? '0').toString()) ?? 0;
      var url = (top['downloadUrl'] ?? top['url'] ?? '').toString().trim();
      var sha = (top['sha256'] ?? '').toString().replaceFirst('sha256:', '').trim().toLowerCase();
      final apks = top['apks'];
      if (apks is Map) {
        final entry = pickApkEntry(apks, myAbis);
        if (entry != null) {
          size = entrySize(entry) == 0 ? size : entrySize(entry);
          if (entryUrl(entry).isNotEmpty) url = entryUrl(entry);
          if (entrySha(entry).isNotEmpty) sha = entrySha(entry);
        }
      }
      final anyMandatory = newer.any((d) => d.data()['mandatory'] == true);
      return AppUpdateInfo(
        id: newer.first.id,
        versionName: (top['versionName'] ?? '').toString(),
        versionCode: codeOf(top),
        title: (top['title'] ?? 'تحديث جديد').toString(),
        description: (top['description'] ?? '').toString(),
        mandatory: anyMandatory,
        apkSize: size,
        imageUrl: (top['imageUrl'] ?? '').toString().trim(),
        // رابط المثبّت المباشر (ويندوز) — الحقل ده هو اللي بيفتحه التطبيق على ويندوز.
        directUrl: url,
        sha256: sha,
      );
    } catch (e) {
      // فشل الفحص (لا إنترنت…): لا نمنع المستخدم من فتح التطبيق، لكن نسجّل السبب بدل ابتلاعه
      debugPrint('AppUpdateService.check failed: $e');
      return null;
    }
  }

  /// معماريات الجهاز بترتيب الأفضلية (مثل arm64-v8a ثم armeabi-v7a).
  static Future<List<String>> deviceAbis() async {
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      return a.supportedAbis.map((e) => e.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> _abis() => deviceAbis();

  /// رابط تنزيل مؤقت للـ APK من السيرفر.
  /// ملاحظة: لو تطبيقك يستدعي الدوال عبر مسار Vercel /api/fn/<name> (كباقي الدوال)
  /// استبدل هذا السطر بنفس دالة الاستدعاء المستخدمة في services/api_functions.dart.
  Future<String> downloadUrl(String updateId) async {
    final res = await FirebaseFunctions.instance
        .httpsCallable('getAppUpdateDownloadUrl')
        .call({'id': updateId, 'abis': await _abis()});
    return sanitizeDownloadUrl((res.data as Map)['url'].toString());
  }
}
