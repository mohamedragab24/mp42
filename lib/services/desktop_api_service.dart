import 'dart:convert';

import 'package:http/http.dart' as http;

import 'rest_auth_service.dart';
import 'taxonomy_service.dart';

/// بيانات التطبيق على ويندوز بتيجي من دوال السيرفر (onCall) مش من Firestore مباشرة،
/// لأن حزم firebase_auth/cloud_firestore مالهاش تنفيذ على ويندوز.
///
/// نفس مسار الـcallables اللي بيستخدمه الويب: POST /api/fn/<name> مع
/// Authorization: Bearer <idToken> وجسم {"data": {...}}.
class DesktopApiService {
  DesktopApiService({String? baseUrl, http.Client? client})
      : _baseUrl = baseUrl ?? 'https://www.fahemt.online',
        _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  /// يبعت الطلب مرة واحدة بالتوكن المحدد.
  Future<http.Response> _send(String name, String idToken, Map<String, dynamic>? data, Duration timeout) {
    return _client
        .post(
          Uri.parse('$_baseUrl/api/fn/$name'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
            // §9.2: كل طلب من تطبيق سطح المكتب بيعلن المنصة، والسيرفر بيرجّع
            // device-mismatch لو الحساب مربوط بجهاز تاني.
            'X-Device-Platform': 'windows',
          },
          body: jsonEncode({'data': data ?? const <String, dynamic>{}}),
        )
        .timeout(timeout);
  }

  /// W-07: أي 401 بيجرّب تجديد الجلسة مرة واحدة ويعيد نفس الطلب، بدل ما كل
  /// الشاشات تقفل برسالة 401 لحد ما المستخدم يعمل خروج ودخول.
  Future<Map<String, dynamic>> _call(String name, String idToken, [Map<String, dynamic>? data, Duration timeout = const Duration(seconds: 25)]) async {
    // `platform: desktop` في كل نداء: السيرفر بيستخدمه في مفتاح التشغيل
    // (playback_policy) وفي منع التشغيل للمحتوى الموبايل فقط (§8.1).
    final payload = <String, dynamic>{'platform': 'desktop'};
    if (data != null) payload.addAll(data);
    var token = idToken;
    var res = await _send(name, token, payload, timeout);
    if (res.statusCode == 401) {
      String? fresh;
      try {
        final s = await RestAuthService().refresh().timeout(const Duration(seconds: 5));
        fresh = s.idToken;
      } catch (_) {
        await RestAuthService().signOut();
        throw DesktopApiException('انتهت الجلسة، سجّل الدخول تاني', code: 'session-expired');
      }
      token = fresh;
      res = await _send(name, token, payload, timeout);
    }

    Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw DesktopApiException('رد غير مفهوم من السيرفر (${res.statusCode})');
    }

    if (res.statusCode != 200) {
      final err = body['error'];
      final message = err is Map ? (err['message'] ?? '') : '';
      // ب-٨: السيرفر بيرجّع كود في status/details. من غير الكود ده الشاشة مش
      // بتعرف تفرّق بين «الحساب مقفول» و«مفيش صلاحية» فكانت بتعرض رسالة عامة.
      String? code;
      if (err is Map) {
        final details = err['details'];
        if (details is Map) {
          final dc = (details['code'] ?? '').toString().trim();
          if (dc.isNotEmpty) code = dc;
        }
        if (code == null || code.isEmpty) {
          final st = (err['status'] ?? '').toString().trim();
          if (st.isNotEmpty) code = _codeFromStatus(st);
        }
      }
      final ex = DesktopApiException(
        message.toString().isEmpty ? 'تعذّر تحميل بياناتك (${res.statusCode})' : message.toString(),
        code: code,
      );
      if (code == 'account-locked') onAccountLocked?.call();
      throw ex;
    }
    // الجسر /api/fn بيرجّع {"data": ...} (شكل firebase functions)، وبعض المسارات
    // بترجّع {"result": ...}. بنقبل الاتنين، وإلا كل القوايم كانت بتطلع فاضية.
    for (final key in const ['result', 'data']) {
      final v = body[key];
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
    }
    return body;
  }

  /// نداء أي دالة onCall بنفس اسمها وحمولتها (نفس اللي الموبايل بيناديها).
  /// مستخدم في أفعال سطح المكتب: شراء، اختبارات، ملفات، تقييمات، شهادات...
  Future<Map<String, dynamic>> call(String name, [Map<String, dynamic> data = const {}, Duration timeout = const Duration(seconds: 25)]) async =>
      _call(name, await token(), data, timeout);

  /// ب-٨: الحساب المقفول بيرجّع account-locked من أي دالة. الشل بيسجّل هنا
  /// التوجيه لشاشة القفل، فأي شاشة بتاخد الرفض من غير ما تعرف هي نفسها.
  static void Function()? onAccountLocked;

  /// تحويل status بتاع Firebase Callable لاسم الكود اللي الشاشات بتستخدمه.
  static String _codeFromStatus(String status) {
    switch (status) {
      case 'FAILED_PRECONDITION':
        return 'failed-precondition';
      case 'PERMISSION_DENIED':
        return 'permission-denied';
      case 'UNAUTHENTICATED':
        return 'unauthenticated';
      case 'RESOURCE_EXHAUSTED':
        return 'resource-exhausted';
      case 'DEADLINE_EXCEEDED':
        return 'deadline-exceeded';
      case 'INVALID_ARGUMENT':
        return 'invalid-argument';
      case 'NOT_FOUND':
        return 'not-found';
      case 'ALREADY_EXISTS':
        return 'already-exists';
      default:
        return status.toLowerCase().replaceAll('_', '-');
    }
  }

  /// ملخص الحساب + الكورسات المشتراة (بيتحقق من التوكن على السيرفر).
  Future<Map<String, dynamic>> bootstrap(String idToken) =>
      _call('desktopBootstrap', idToken);

  /// كورس واحد بدروسه — بيرفض لو مفيش شراء ساري.
  Future<Map<String, dynamic>> course(String idToken, String courseId) =>
      _call('desktopCourse', idToken, {'courseId': courseId});

  /// توكن صالح من الجلسة المحفوظة (بيتجدّد لوحده لو انتهى).
  Future<String> token() async {
    final h = await RestAuthService().authHeaders();
    return (h['Authorization'] ?? '').replaceFirst('Bearer ', '');
  }

  /// بيانات تابات سطح المكتب: courses / groups / istifhams (أو all).
  Future<Map<String, dynamic>> feed({
    String section = 'all',
    String category = '',
    String categorySub = '',
    String categoryGroupId = '',
    String categoryOptionId = '',
  }) async =>
      _call('desktopFeed', await token(), {
        'section': section,
        if (category.isNotEmpty) 'category': category,
        // الشجرة القديمة (W-57) — بتفضل مدعومة لحد ما الترحيل يخلص.
        if (categorySub.isNotEmpty) 'categorySub': categorySub,
        // تصنيفات `getCategories` الجديدة: الفلترة بالمعرّفات مش بالنص.
        if (categoryGroupId.isNotEmpty) 'categoryGroupId': categoryGroupId,
        if (categoryOptionId.isNotEmpty) 'categoryOptionId': categoryOptionId,
      });

  /// W-56/W-57: شجرة التصنيفات + أعداد كل تصنيف من نفس رد الـfeed (عشان الكاش
  /// والأعداد يبقوا متسقين). لو الرد مافيهوش شجرة بنرجع لـ`/api/taxonomy`.
  Future<({Taxonomy taxonomy, Map<String, int> counts, bool truncated})> taxonomyBundle() async {
    final data = await _call('desktopFeed', await token(), {'section': 'categories'});
    var taxonomy = Taxonomy.empty;
    final rawTax = data['taxonomy'];
    if (rawTax is Map) taxonomy = Taxonomy.fromJson(Map<String, dynamic>.from(rawTax));
    if (taxonomy.isEmpty) {
      taxonomy = await TaxonomyService.instance.load();
    }
    final counts = <String, int>{};
    final rawCounts = data['counts'];
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        final n = v is num ? v.toInt() : int.tryParse('$v');
        if (n != null) counts['$k'] = n;
      });
    }
    return (taxonomy: taxonomy, counts: counts, truncated: data['countsTruncated'] == true);
  }

  /// التصنيفات المتاحة للفلترة.
  Future<List<String>> categories() async {
    final data = await _call('desktopFeed', await token(), {'section': 'categories'});
    final raw = data['categories'];
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
  }

  /// المفهمين — نفس دالة السيرفر اللي بيستخدمها الموبايل والويب.
  Future<Map<String, dynamic>> publicProfiles({String role = 'mufhem'}) async =>
      _call('getPublicProfiles', await token(), {'role': role});

  /// وضع الحساب الحالي (مفهم/مستفهم).
  Future<Map<String, dynamic>> myRole() async => _call('desktopRole', await token(), const {});

  /// تبديل الوضع.
  Future<Map<String, dynamic>> setRole(String role) async =>
      _call('desktopRole', await token(), {'set': role});

  /// حالة طلب حذف الحساب.
  Future<Map<String, dynamic>> accountStatus() async =>
      _call('getDeletionStatus', await token(), const {});

  /// إلغاء طلب حذف الحساب.
  Future<Map<String, dynamic>> cancelDeletion() async =>
      _call('cancelDeletionRequest', await token(), const {});

  /// ج-٩: إلغاء الاستفهام من ناحية المفهم (نفس دالة السيرفر).
  /// الرد فيه `{ok, restriction}` — والتقييد بيرجع `{active, untilMs, count, type}`.
  Future<Map<String, dynamic>> cancelIstifham({
    required String requestId,
    required String reasonCode,
    String reasonNote = '',
  }) async =>
      _call('cancelIstifham', await token(), {
        'requestId': requestId,
        'reasonCode': reasonCode,
        'reasonNote': reasonNote,
      });

  /// شهاداتي — نفس دالة getMyCertificates اللي بيستخدمها الموبايل.
  Future<Map<String, dynamic>> myCertificates() async =>
      _call('getMyCertificates', await token(), const {});

  /// عمل بورتفوليو واحد.
  Future<Map<String, dynamic>> workDetail(String workId) async =>
      _call('desktopWork', await token(), {'workId': workId});

  /// بروفايل مفهم + أعماله.
  Future<Map<String, dynamic>> mufhemProfile(String mufhemId) async =>
      _call('desktopMufhem', await token(), {'mufhemId': mufhemId});

  /// مجموعة واحدة بكل محتواها.
  Future<Map<String, dynamic>> groupDetail(String groupId) async =>
      _call('desktopGroup', await token(), {'groupId': groupId});

  /// استفهام واحد + عروضه.
  Future<Map<String, dynamic>> istifhamDetail(String istifhamId) async =>
      _call('desktopIstifham', await token(), {'istifhamId': istifhamId});

  /// كورس واحد بدروسه (شاشة الكورس على سطح المكتب).
  Future<Map<String, dynamic>> courseDetail(String courseId) async =>
      _call('desktopCourse', await token(), {'courseId': courseId});

  /// رابط تشغيل درس. بيرجّع {allowed:false} لو صاحب الكورس قافل التشغيل على اللابتوب.
  Future<Map<String, dynamic>> playback({
    required String courseId,
    required String lessonId,
    required String deviceId,
    String kind = 'course',
  }) async =>
      _call('getDesktopPlayback', await token(), {
        'kind': kind,
        'id': courseId,
        'itemId': lessonId,
        'deviceId': deviceId,
      });

  /// W-34: رابط تشغيل فيديو عمل (نفس نموذج الكورس: جلسة مربوطة بالجهاز).
  Future<Map<String, dynamic>> workPlayback({
    required String workId,
    required String deviceId,
  }) async =>
      _call('getDesktopPlayback', await token(), {
        'kind': 'work',
        'id': workId,
        'itemId': workId,
        'deviceId': deviceId,
      });

  /// W-35: ثواني مشاهدة العمل (١..١٨٠ لكل نداء) + عدّاد المشاهدات مرة واحدة.
  Future<Map<String, dynamic>> reportWorkWatchTime({required String workId, required int seconds}) async =>
      _call('reportWorkWatchTime', await token(), {'workId': workId, 'seconds': seconds});

  /// تجديد الرابط لنفس الجهاز (كل دقيقة). لو جهاز تاني خد الجلسة بيرجّع ok=false.
  Future<Map<String, dynamic>> renewPlayback({
    required String courseId,
    required String lessonId,
    required String sessionId,
    required String deviceId,
    String kind = 'course',
  }) async =>
      _call('renewDesktopPlayback', await token(), {
        'kind': kind,
        'id': courseId,
        'itemId': lessonId,
        'sessionId': sessionId,
        'deviceId': deviceId,
      });

  /// إغلاق جلسة المشاهدة (بيسيب الجلسة لجهاز تاني).
  Future<void> endPlayback({
    required String courseId,
    required String lessonId,
    required String deviceId,
    String kind = 'course',
  }) async {
    try {
      await _call('endDesktopPlayback', await token(), {
        'kind': kind,
        'id': courseId,
        'itemId': lessonId,
        'deviceId': deviceId,
      });
    } catch (_) {
      // مش مشكلة: الجلسة بتنتهي لوحدها بعد فترة خمول.
    }
  }
}

class DesktopApiException implements Exception {
  DesktopApiException(this.message, {this.code});
  final String message;

  /// كود مختصر للتمييز (مثلاً session-expired) — الواجهة بتستخدمه للتوجيه.
  final String? code;
  @override
  String toString() => message;
}
