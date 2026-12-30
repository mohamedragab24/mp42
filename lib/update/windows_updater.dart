import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../services/authenticode_windows.dart';
import '../services/update_downloader.dart';
import '../services/update_verifier.dart';

/// تنزيل وتثبيت تحديث ويندوز من جوه التطبيق (مش فتح لينك في المتصفح).
///
/// بيستخدم نفس واجهة [UpdateDownloaderBase] بتاعة أندرويد، عشان شاشة التحديث
/// (تقدم، إلغاء، إعادة محاولة) تفضل زي ما هي على المنصتين.
///
/// الأمان: الملف المنزّل بيتحقق من حجمه وبصمته (sha256) مقابل مستند التحديث
/// قبل تشغيله، ولو مش مطابق بيتمسح ومش بيتشغّل خالص.
class WindowsUpdateDownloader implements UpdateDownloaderBase {
  WindowsUpdateDownloader._();

  static final WindowsUpdateDownloader instance = WindowsUpdateDownloader._();

  /// المثبّت عندنا Inno Setup، فالعلم الصامت `/SILENT` (مش `/S`).
  /// `/CLOSEAPPLICATIONS` بيقفل التطبيق القديم، و`/NORESTART` عشان إحنا اللي نعيد التشغيل.
  static const List<String> installArgs = <String>[
    '/SILENT',
    '/CLOSEAPPLICATIONS',
    '/NORESTART',
  ];

  /// إعادات تلقائية قبل ما نقول للمستخدم إن التنزيل فشل: المحاولة الأولى + 4 إعادات.
  /// كان التنزيل بيقطع (شبكة بطيئة/اتصال قفل) فالمستخدم كان بيلاقي زرار
  /// «استكمال التنزيل» ويدوسه بنفسه كل شوية. دلوقتي بنكمل لوحدنا من نفس النقطة.
  static const int maxAttempts = 5;

  /// لو مفيش بايت نزل خلال المدة دي نعتبر الاتصال مات (مش بنستنى للأبد).
  static const Duration stallTimeout = Duration(seconds: 60);

  /// أول فترة انتظار بين المحاولات، وبتتضاعف بعدها (2s, 4s, 8s, 16s).
  static const Duration firstBackoff = Duration(seconds: 2);

  UpdateDownloadState _state = const UpdateDownloadState();
  http.Client? _client;
  bool _paused = false;
  bool _cancelled = false;
  String _url = '';
  int _expectedSize = 0;
  String _expectedSha256 = '';

  static String get _sep => Platform.pathSeparator;

  /// مجلد المثبتات المؤقتة — يتمسح في بداية التشغيل بعد ما التحديث يتثبت.
  static Directory get dir =>
      Directory('${Directory.systemTemp.path}${_sep}fahemt-update');

  /// يحذف مثبتات قديمة عند فتح التطبيق. الملفات الحديثة (أقل من 10 دقايق)
  /// بتتساب لأن المثبّت ممكن يكون لسه شغال بيها.
  static Future<void> cleanupStale() async {
    if (!Platform.isWindows) return;
    try {
      final d = dir;
      if (!await d.exists()) return;
      final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
      await for (final e in d.list(followLinks: false)) {
        if (e is! File) continue;
        try {
          final st = await e.stat();
          if (st.modified.isBefore(cutoff)) await e.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  @override
  Future<UpdateDownloadState> status() async => _state;

  @override
  Future<UpdateDownloadState> start({
    required String url,
    required int versionCode,
    required String versionName,
    required int total,
    int expectedSize = 0,
    String expectedSha256 = '',
  }) async {
    _url = url;
    _expectedSize = expectedSize;
    _expectedSha256 = expectedSha256;
    _paused = false;
    _cancelled = false;
    final d = dir;
    await d.create(recursive: true);
    final file = File('${d.path}${_sep}FahemtSetup-$versionName.exe');
    _state = UpdateDownloadState(
      status: UpdateDownloadStatus.downloading,
      bytes: 0,
      total: total,
      path: file.path,
      versionCode: versionCode,
    );
    unawaited(_run(file: file, versionCode: versionCode, total: total));
    return _state;
  }

  @override
  Future<UpdateDownloadState> pause() async {
    _paused = true;
    _client?.close();
    _state = UpdateDownloadState(
      status: UpdateDownloadStatus.paused,
      bytes: _state.bytes,
      total: _state.total,
      path: _state.path,
      versionCode: _state.versionCode,
    );
    return _state;
  }

  @override
  Future<UpdateDownloadState> resume() async {
    final path = _state.path;
    if (path == null || _url.isEmpty) return _state;
    _paused = false;
    _cancelled = false;
    _state = UpdateDownloadState(
      status: UpdateDownloadStatus.downloading,
      bytes: _state.bytes,
      total: _state.total,
      path: path,
      versionCode: _state.versionCode,
    );
    unawaited(_run(file: File(path), versionCode: _state.versionCode, total: _state.total));
    return _state;
  }

  @override
  Future<UpdateDownloadState> cancel() async {
    _cancelled = true;
    _paused = false;
    _client?.close();
    final path = _state.path;
    if (path != null) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    _state = const UpdateDownloadState();
    return _state;
  }

  /// يشغّل المثبّت (بعد التحقق) ويقفل التطبيق القديم.
  /// يرجّع 'started' أو 'missing' أو 'failed'.
  @override
  Future<String> install(String path) async {
    final f = File(path);
    if (!await f.exists()) return 'missing';
    final v = await UpdateVerifier.verify(
      path: path,
      expectedSize: _expectedSize,
      expectedSha256: _expectedSha256,
    );
    if (!v.ok) {
      try {
        await f.delete();
      } catch (_) {}
      _state = UpdateDownloadState(
        status: UpdateDownloadStatus.failed,
        bytes: 0,
        total: _state.total,
        path: path,
        versionCode: _state.versionCode,
        error: v.reason,
      );
      return 'failed';
    }
    // W-11: توقيع Authenticode. الملف اللي توقيعه غلط بيتمسح وبيترفض.
    // غير الموقّع بيتساب لأن شهادة التوقيع لسه مااتحطتش في الـCI.
    final sig = AuthenticodeVerifier.verify(path);
    if (AuthenticodeVerifier.isBroken(sig)) {
      try {
        await f.delete();
      } catch (_) {}
      _state = UpdateDownloadState(
        status: UpdateDownloadStatus.failed,
        bytes: 0,
        total: _state.total,
        path: path,
        versionCode: _state.versionCode,
        error: 'الملف مش موثوق: ${AuthenticodeVerifier.describe(sig)}',
      );
      return 'failed';
    }
    try {
      await Process.start(path, installArgs, mode: ProcessStartMode.detached);
    } catch (_) {
      return 'failed';
    }
    // التطبيق القديم يقفل بعد ما المثبّت يبدأ، والمثبت المؤقت يتمسح عند
    // التشغيل الجاي (cleanupStale) لأن المثبّت محتاج الملف دلوقتي.
    unawaited(Future<void>.delayed(const Duration(seconds: 2), () => exit(0)));
    return 'started';
  }

  /// رابط التحديث بييجي من المانيفست، ووصل من السيرفر رابط مكرّر السكيم
  /// (`https://https://...`) فالتنزيل كان بيفشل فورًا ويفضل يعرض «استكمال التنزيل».
  /// بنصلّح الشكل هنا كمان عشان التحديث يوصل حتى لو المانيفست اتكتب غلط.
  static Uri? parseDownloadUrl(String raw) {
    var s = raw.trim();
    for (var i = 0; i < 3; i++) {
      final lower = s.toLowerCase();
      if (lower.startsWith('https://https://') || lower.startsWith('https://http://')) {
        s = s.substring('https://'.length);
      } else if (lower.startsWith('http://https://') || lower.startsWith('http://http://')) {
        s = s.substring('http://'.length);
      } else {
        break;
      }
    }
    final u = Uri.tryParse(s);
    if (u == null) return null;
    if (u.scheme != 'http' && u.scheme != 'https') return null;
    final host = u.host;
    if (host.isEmpty) return null;
    if (!host.contains('.') && host != 'localhost') return null;
    return u;
  }

  static String _httpMessage(int code) {
    if (code == 401 || code == 403) {
      return 'رابط التحديث مش متاح ($code). الملف ممكن يكون اتنقل — كلّم الدعم.';
    }
    if (code == 404 || code == 410) {
      return 'ملف التحديث مش موجود على السيرفر ($code). كلّم الدعم.';
    }
    return 'السيرفر رد $code';
  }

  void _fail(File file, int versionCode, int total, String message) {
    _state = UpdateDownloadState(
      status: UpdateDownloadStatus.failed,
      bytes: _state.bytes,
      total: _state.total > 0 ? _state.total : total,
      path: file.path,
      versionCode: versionCode,
      error: message,
    );
  }

  static String _reason(Object? e) {
    if (e is TimeoutException) return 'الشبكة بطيئة والتنزيل وقف';
    if (e is SocketException) return 'مفيش اتصال بالسيرفر';
    if (e is HttpException) return 'الاتصال بالسيرفر اتقطع';
    final t = (e?.toString() ?? '').trim();
    if (t.isEmpty) return 'سبب غير معروف';
    return t.length > 120 ? t.substring(0, 120) : t;
  }

  Future<void> _run({required File file, required int versionCode, required int total}) async {
    final uri = parseDownloadUrl(_url);
    if (uri == null) {
      _fail(file, versionCode, total, 'رابط التحديث غير صالح. كلّم الدعم.');
      return;
    }
    Object? lastError;
    String? lastMessage;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (_paused || _cancelled) return;
      try {
        final r = await _attempt(uri: uri, file: file, versionCode: versionCode, total: total);
        if (r == null) return; // خلص، أو اتوقف مؤقتًا، أو اتلغى
        lastMessage = r.message;
        if (!r.retryable) {
          _fail(file, versionCode, total, r.message);
          return;
        }
      } catch (e) {
        if (_cancelled || _paused) return;
        lastError = e;
        lastMessage = _reason(e);
      }
      if (_paused || _cancelled) return;
      if (attempt == maxAttempts) break;
      _state = UpdateDownloadState(
        status: UpdateDownloadStatus.downloading,
        bytes: _state.bytes,
        total: _state.total > 0 ? _state.total : total,
        path: file.path,
        versionCode: versionCode,
        error: 'بنعيد المحاولة تلقائيًا ($attempt/$maxAttempts)…',
      );
      await Future<void>.delayed(firstBackoff * (1 << (attempt - 1)));
    }
    _fail(file, versionCode, total, 'تعذر تنزيل التحديث بعد $maxAttempts محاولات: ${lastMessage ?? _reason(lastError)}');
  }

  /// محاولة تنزيل واحدة. بترجع null لو خلصت/اتوقفت، وإلا سبب الفشل وهل يتكرر.
  Future<_AttemptResult?> _attempt({
    required Uri uri,
    required File file,
    required int versionCode,
    required int total,
  }) async {
    var start = 0;
    if (await file.exists()) start = await file.length();
    // ملف أكبر من الحجم المتوقع = تنزيل قديم/تالف، فبنبدأ من الأول.
    if (_expectedSize > 0 && start > _expectedSize) {
      try {
        await file.delete();
      } catch (_) {}
      start = 0;
    }
    final req = http.Request('GET', uri);
    if (start > 0) req.headers['Range'] = 'bytes=$start-';
    final client = http.Client();
    _client = client;
    try {
      final res = await client.send(req).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200 && res.statusCode != 206) {
        final retryable = res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429;
        return _AttemptResult(_httpMessage(res.statusCode), retryable: retryable);
      }
      final append = start > 0 && res.statusCode == 206;
      if (!append) start = 0;
      final expectedTotal = _expectedSize > 0
          ? _expectedSize
          : (total > 0 ? total : start + (res.contentLength ?? 0));
      final raf = await file.open(mode: append ? FileMode.append : FileMode.write);
      var written = start;
      try {
        // timeout على الـstream: لو الاتصال سكت أكتر من stallTimeout بنقطع ونعيد.
        await for (final chunk in res.stream.timeout(stallTimeout)) {
          if (_paused || _cancelled) break;
          await raf.writeFrom(chunk);
          written += chunk.length;
          _state = UpdateDownloadState(
            status: UpdateDownloadStatus.downloading,
            bytes: written,
            total: expectedTotal,
            path: file.path,
            versionCode: versionCode,
          );
        }
      } finally {
        await raf.close();
      }
      if (_cancelled) return null;
      if (_paused) {
        _state = UpdateDownloadState(
          status: UpdateDownloadStatus.paused,
          bytes: written,
          total: expectedTotal,
          path: file.path,
          versionCode: versionCode,
        );
        return null;
      }
      // ناقص؟ يبقى الاتصال قطع في النص — منعيد من نفس النقطة.
      if (expectedTotal > 0 && written < expectedTotal) {
        return _AttemptResult('التنزيل اتقطع عند $written من $expectedTotal بايت');
      }
      // التحقق قبل ما نعتبر التنزيل مكتمل: الحجم والبصمة من مستند التحديث.
      final v = await UpdateVerifier.verify(
        path: file.path,
        expectedSize: _expectedSize,
        expectedSha256: _expectedSha256,
      );
      if (!v.ok) {
        // البصمة مش مطابقة = الملف تالف. بنمسحه ونحاول تاني من الأول.
        try {
          await file.delete();
        } catch (_) {}
        final why = (v.reason ?? '').trim();
        return _AttemptResult('الملف المنزّل مش مطابق${why.isEmpty ? '' : ' ($why)'}');
      }
      _state = UpdateDownloadState(
        status: UpdateDownloadStatus.completed,
        bytes: written,
        total: expectedTotal,
        path: file.path,
        versionCode: versionCode,
      );
      return null;
    } finally {
      _client = null;
      client.close();
    }
  }
}

/// نتيجة محاولة تنزيل واحدة.
class _AttemptResult {
  final String message;
  final bool retryable;
  const _AttemptResult(this.message, {this.retryable = true});
}
