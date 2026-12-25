import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'dart:io' show File, Platform;

import 'package:path_provider/path_provider.dart';

import 'dpapi.dart';
import 'package:http/http.dart' as http;

/// خطأ مصادقة موحّد: كود ثابت + رسالة عربية جاهزة للمستخدم.
///
/// كل نداء في طبقة المصادقة بيرمي [RestAuthException]، ومفيش أي مسار
/// بيرجّع نص الخطأ الخام من Google للمستخدم.
class RestAuthException implements Exception {
  const RestAuthException(this.code, this.messageAr, {this.detail});

  /// كود ثابت نستخدمه في التطبيق (مش كود Google الخام).
  final String code;

  /// رسالة عربية مفهومة تظهر للمستخدم كما هي.
  final String messageAr;

  /// التفاصيل التقنية — للسجل فقط، مش للعرض.
  final String? detail;

  @override
  String toString() => 'RestAuthException($code): $messageAr';
}

/// جلسة دخول محفوظة على الجهاز.
class RestAuthSession {
  const RestAuthSession({
    required this.uid,
    required this.email,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAtMs,
    this.displayName,
    this.phone,
  });

  final String uid;
  final String email;
  final String idToken;
  final String refreshToken;
  final int expiresAtMs;
  final String? displayName;
  final String? phone;

  bool get isExpired => DateTime.now().millisecondsSinceEpoch >= expiresAtMs - 60000;

  RestAuthSession copyWith({String? idToken, String? refreshToken, int? expiresAtMs}) =>
      RestAuthSession(
        uid: uid,
        email: email,
        idToken: idToken ?? this.idToken,
        refreshToken: refreshToken ?? this.refreshToken,
        expiresAtMs: expiresAtMs ?? this.expiresAtMs,
        displayName: displayName,
        phone: phone,
      );

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'email': email,
        'idToken': idToken,
        'refreshToken': refreshToken,
        'expiresAtMs': expiresAtMs,
        'displayName': displayName,
        'phone': phone,
      };

  static RestAuthSession? fromJson(Map<String, dynamic>? m) {
    if (m == null) return null;
    final id = (m['idToken'] ?? '').toString();
    final rt = (m['refreshToken'] ?? '').toString();
    if (id.isEmpty || rt.isEmpty) return null;
    return RestAuthSession(
      uid: (m['uid'] ?? '').toString(),
      email: (m['email'] ?? '').toString(),
      idToken: id,
      refreshToken: rt,
      expiresAtMs: int.tryParse('${m['expiresAtMs'] ?? 0}') ?? 0,
      displayName: m['displayName']?.toString(),
      phone: m['phone']?.toString(),
    );
  }
}

/// تسجيل الدخول على ويندوز عبر Identity Toolkit REST.
///
/// السبب: حزمة `firebase_auth` الرسمية مالهاش تنفيذ لويندوز، فأي نداء
/// لـ signInWithEmailAndPassword بيرجع PlatformException بكود channel-error
/// قبل أي تحقق فعلي. هنا بنستخدم نفس الـAPI اللي بيستخدمه الويب.
class RestAuthService {
  RestAuthService({String? apiKey})
      : _apiKey = apiKey ?? _defaultWebApiKey;

  /// مفتاح الويب الخاص بمشروع Firebase (نفس المفتاح المستخدم في firebase_options).
  static const String _defaultWebApiKey = 'AIzaSyBJiLEz_fqnoeYgcWZXwgO-SXwI-n_HPJM';

  static const String _storageKey = 'fahemt_rest_session_v1';

  final String _apiKey;
  /// تخزين الجلسة في ملف داخل مجلد بيانات التطبيق (مستخدم ويندوز واحد لكل ملف).
  /// اتغيّر من flutter_secure_storage لأن الـplugin بتاعه على ويندوز محتاج مكوّن ATL
  /// من Visual Studio (atlstr.h) اللي مش موجود على رانر البناء — والملف هنا مقفول
  /// على حساب المستخدم في %APPDATA% وبيرجّع idToken بس (مفيش كلمة سر متخزنة).
  Future<File> _sessionFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}fahemt_session.json');
  }

  /// الجلسة مشتركة بين كل نسخ الخدمة: الدخول بيحصل على نسخة، وأي طلب بعد كده
  /// (DesktopApiService) بيبني نسخة جديدة — لو الجلسة كانت على النسخة بس،
  /// persist() بترجع فورًا (s == null) والطلب بيرجع no-session.
  static RestAuthSession? _sharedSession;
  RestAuthSession? get _session => _sharedSession;
  set _session(RestAuthSession? value) => _sharedSession = value;
  RestAuthSession? get session => _session;
  bool get isSignedIn => _session != null;

  static const String _signInUrl =
      'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword';
  static const String _refreshUrl = 'https://securetoken.googleapis.com/v1/token';

  /// تسجيل دخول بالبريد وكلمة المرور. بيرمي [RestAuthException] برسالة عربية.
  Future<RestAuthSession> signIn(String email, String password) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      throw const RestAuthException('empty-email', 'اكتب البريد الإلكتروني');
    }
    if (password.isEmpty) {
      throw const RestAuthException('empty-password', 'اكتب كلمة المرور');
    }

    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_signInUrl?key=$_apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': trimmedEmail,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw RestAuthException(
        'network',
        'اتأكد من الاتصال بالإنترنت وجرّب تاني.',
        detail: '$e',
      );
    }

    final body = _decode(res.body);
    if (res.statusCode != 200) {
      throw _mapError(body);
    }

    final idToken = (body['idToken'] ?? '').toString();
    final refreshToken = (body['refreshToken'] ?? '').toString();
    final localId = (body['localId'] ?? '').toString();
    if (idToken.isEmpty || refreshToken.isEmpty || localId.isEmpty) {
      throw RestAuthException(
        'bad-response',
        'تعذّر تسجيل الدخول. جرّب تاني، ولو استمرت المشكلة ابعتلنا التفاصيل.',
        detail: 'missing token fields: ${body.keys.join(",")}',
      );
    }

    final expiresIn = int.tryParse('${body['expiresIn'] ?? 3600}') ?? 3600;
    final session = RestAuthSession(
      uid: localId,
      email: (body['email'] ?? trimmedEmail).toString(),
      displayName: body['displayName']?.toString(),
      idToken: idToken,
      refreshToken: refreshToken,
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
    );
    // W-05: الدخول مابيحفظش الجلسة على الديسك. الحفظ بيحصل بعد ما السيرفر
    // يتحقق منها (bootstrap) عن طريق persist()، عشان مايفضلش توكن لدخول
    // لسه مااتأكدش.
    _session = session;
    return session;
  }

  /// W-41: «نسيت كلمة المرور» على ويندوز — Identity Toolkit REST بدل FirebaseAuth.
  Future<void> sendPasswordReset(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      throw const RestAuthException('empty-email', 'اكتب البريد الإلكتروني');
    }
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'requestType': 'PASSWORD_RESET', 'email': trimmed}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw RestAuthException('network', 'اتأكد من الاتصال بالإنترنت وجرّب تاني.', detail: '$e');
    }
    if (res.statusCode != 200) throw _mapError(_decode(res.body));
  }

  /// W-41: دخول بتوكن مخصص (بعد completeSignup على ويندوز) — نفس شكل signIn.
  Future<RestAuthSession> signInWithCustomToken(String token) async {
    if (token.trim().isEmpty) {
      throw const RestAuthException('empty-token', 'التوكن المخصص فاضي');
    }
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=$_apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'token': token.trim(), 'returnSecureToken': true}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw RestAuthException('network', 'اتأكد من الاتصال بالإنترنت وجرّب تاني.', detail: '$e');
    }
    final body = _decode(res.body);
    if (res.statusCode != 200) throw _mapError(body);
    final idToken = (body['idToken'] ?? '').toString();
    final refreshToken = (body['refreshToken'] ?? '').toString();
    final localId = (body['localId'] ?? '').toString();
    if (idToken.isEmpty || refreshToken.isEmpty || localId.isEmpty) {
      throw RestAuthException(
        'bad-response',
        'تعذّر إكمال إنشاء الحساب. جرّب تسجيل الدخول.',
        detail: 'missing token fields: ${body.keys.join(",")}',
      );
    }
    final expiresIn = int.tryParse('${body['expiresIn'] ?? 3600}') ?? 3600;
    final session = RestAuthSession(
      uid: localId,
      email: (body['email'] ?? '').toString(),
      displayName: body['displayName']?.toString(),
      idToken: idToken,
      refreshToken: refreshToken,
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
    );
    _session = session;
    return session;
  }

  /// يكتب الجلسة الحالية على القرص (W-05) — بيتنادى بعد نجاح التحقق من السيرفر.
  Future<void> persist() async {
    final s = _session;
    if (s == null) return;
    await _persist(s);
  }

  /// هل فيه جلسة محفوظة على الجهاز؟ بيفرّق بين «التوكن منتهي والجلسة موجودة»
  /// و«مفيش جلسة خالص» وقت انقطاع الشبكة (W-06).
  Future<bool> hasStoredSession() async {
    try {
      return (await _readStored()) != null;
    } catch (_) {
      return false;
    }
  }

  /// يرجّع جلسة صالحة (ويجدّدها لو قربت تنتهي)، أو null لو مفيش جلسة محفوظة.
  Future<RestAuthSession?> restore() async {
    final saved = RestAuthSession.fromJson(await _readStored());
    if (saved == null) return null;
    _session = saved;
    if (saved.isExpired) {
      try {
        return await refresh();
      } on RestAuthException catch (e) {
        // التوكن مرفوض/منتهي تمامًا: نمسح الجلسة ونرجّع المستخدم لشاشة الدخول
        if (e.code == 'session-expired' || e.code == 'token-revoked') {
          await signOut();
          return null;
        }
        rethrow;
      }
    }
    return saved;
  }

  /// تجديد الـidToken بالـrefreshToken.
  Future<RestAuthSession> refresh() async {
    final current = _session ?? RestAuthSession.fromJson(await _readStored());
    if (current == null) {
      throw const RestAuthException('no-session', 'لازم تسجل الدخول الأول.');
    }

    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_refreshUrl?key=$_apiKey'),
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: {
              'grant_type': 'refresh_token',
              'refresh_token': current.refreshToken,
            },
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw RestAuthException('network', 'اتأكد من الاتصال بالإنترنت وجرّب تاني.', detail: '$e');
    }

    final body = _decode(res.body);
    if (res.statusCode != 200) {
      final err = (body['error'] ?? '').toString().toUpperCase();
      if (err == 'TOKEN_EXPIRED' || err == 'INVALID_REFRESH_TOKEN' || err == 'USER_NOT_FOUND') {
        throw RestAuthException('session-expired', 'انتهت الجلسة. سجّل الدخول تاني.', detail: err);
      }
      if (err == 'USER_DISABLED') {
        throw const RestAuthException('user-disabled', 'الحساب موقوف. كلّم الدعم.');
      }
      throw RestAuthException(
        'refresh-failed',
        'تعذّر تجديد الجلسة. سجّل الدخول تاني.',
        detail: '${res.statusCode} $err',
      );
    }

    final idToken = (body['id_token'] ?? '').toString();
    final refreshToken = (body['refresh_token'] ?? current.refreshToken).toString();
    final expiresIn = int.tryParse('${body['expires_in'] ?? 3600}') ?? 3600;
    if (idToken.isEmpty) {
      throw const RestAuthException('refresh-failed', 'تعذّر تجديد الجلسة. سجّل الدخول تاني.');
    }

    final next = current.copyWith(
      idToken: idToken,
      refreshToken: refreshToken,
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
    );
    await _persist(next);
    return next;
  }

  /// تسجيل خروج: يمسح الجلسة من الذاكرة ومن الجهاز، وبيرجّع true لو الملف
  /// اتأكد إنه مش موجود بعد الحذف (الواجهة بتعتمد على القيمة دي).
  Future<bool> signOut() async {
    _session = null;
    try {
      final f = await _sessionFile();
      if (await f.exists()) await f.delete();
      return !(await f.exists());
    } catch (e) {
      debugPrint('RestAuthService.signOut: $e');
      return false;
    }
  }

  /// هيدرز جاهزة لأي نداء بيانات: التوكن دايمًا صالح (بيتجدّد تلقائيًا).
  Future<Map<String, String>> authHeaders() async {
    var s = _session ?? await restore();
    if (s == null) {
      throw const RestAuthException('no-session', 'لازم تسجل الدخول الأول.');
    }
    if (s.isExpired) s = await refresh();
    return {
      'Authorization': 'Bearer ${s.idToken}',
      'Content-Type': 'application/json',
    };
  }

  /// غلاف الملف المشفّر: {"v":2,"enc":"dpapi","data":"<base64>"}.
  /// أي ملف قديم (v غير موجود) بيتقرا مرة واحدة كنص صريح وبيتشفّر فورًا.
  static const int _envelopeVersion = 2;

  Future<void> _persist(RestAuthSession s) async {
    _session = s;
    try {
      final f = await _sessionFile();
      final plain = utf8.encode(jsonEncode(s.toJson()));
      if (!Dpapi.isAvailable) {
        // أندرويد/iOS مش بيستخدموا التخزين ده أصلًا (فيهم firebase_auth)،
        // وDPAPI مالوش وجود بره ويندوز — بنكتب نص صريح بحدود المنصة دي بس.
        await f.writeAsString(utf8.decode(plain), flush: true);
        return;
      }
      final cipher = Dpapi.protect(Uint8List.fromList(plain));
      final envelope = jsonEncode({
        'v': _envelopeVersion,
        'enc': 'dpapi',
        'data': base64Encode(cipher),
      });
      await f.writeAsString(envelope, flush: true);
    } catch (e) {
      debugPrint('RestAuthService._persist: $e');
    }
  }

  Future<Map<String, dynamic>?> _readStored() async {
    try {
      final f = await _sessionFile();
      final raw = (await f.exists()) ? await f.readAsString() : null;
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;

      // ملف مشفّر (الشكل الجديد)
      if (decoded['enc'] == 'dpapi' && decoded['data'] is String) {
        if (!Dpapi.isAvailable) return null;
        final plain = Dpapi.unprotect(base64Decode(decoded['data'] as String));
        if (plain == null) {
          // مش بتاع نفس المستخدم/الجهاز — بنمسحه ونسيب المستخدم يسجل دخول تاني.
          try { await f.delete(); } catch (_) {}
          return null;
        }
        final inner = jsonDecode(utf8.decode(plain));
        return inner is Map<String, dynamic> ? inner : null;
      }

      // ملف قديم غير مشفّر: بنقراه مرة واحدة وبعدين بنشفّره ونمسح النص الصريح.
      if (Dpapi.isAvailable) {
        try {
          final legacy = RestAuthSession.fromJson(decoded);
          if (legacy != null) await _persist(legacy);
        } catch (e) {
          debugPrint('RestAuthService._readStored: upgrade failed $e');
        }
      }
      return decoded;
    } catch (e) {
      debugPrint('RestAuthService._readStored: $e');
      return null;
    }
  }

  Map<String, dynamic> _decode(String raw) {
    if (raw.isEmpty) return <String, dynamic>{};
    try {
      final d = jsonDecode(raw);
      return d is Map<String, dynamic> ? d : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// تحويل أكواد Identity Toolkit لأكواد ثابتة + رسالة عربية.
  RestAuthException _mapError(Map<String, dynamic> body) {
    final err = body['error'];
    final rawCode = err is Map ? (err['message'] ?? '').toString().toUpperCase() : '';
    final detail = err is Map ? jsonEncode(err) : '$err';

    switch (rawCode) {
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_PASSWORD':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'INVALID_EMAIL':
      case 'MISSING_PASSWORD':
        return RestAuthException(
          'invalid-credentials',
          'البريد أو كلمة المرور غلط. اتأكد من البيانات وجرّب تاني.',
          detail: detail,
        );
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return RestAuthException(
          'too-many-attempts',
          'محاولات كتير في وقت قصير. استنى شوية وجرّب تاني.',
          detail: detail,
        );
      case 'USER_DISABLED':
        return RestAuthException('user-disabled', 'الحساب موقوف. كلّم الدعم.', detail: detail);
      case 'OPERATION_NOT_ALLOWED':
      case 'API_KEY_INVALID':
      case 'PROJECT_NOT_FOUND':
        return RestAuthException(
          'config',
          'إعداد تسجيل الدخول غير مكتمل على النسخة دي. حدّث التطبيق أو كلّم الدعم.',
          detail: detail,
        );
      case 'NETWORK_REQUEST_FAILED':
        return RestAuthException('network', 'اتأكد من الاتصال بالإنترنت وجرّب تاني.', detail: detail);
      default:
        return RestAuthException(
          'unknown',
          'تعذّر تسجيل الدخول. جرّب تاني، ولو استمرت المشكلة ابعتلنا التفاصيل.',
          detail: rawCode.isEmpty ? detail : '$rawCode :: $detail',
        );
    }
  }
}
