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

  Future<void> _run({required File file, required int versionCode, required int total}) async {
    try {
      var start = 0;
      if (await file.exists()) start = await file.length();
      final req = http.Request('GET', Uri.parse(_url));
      if (start > 0) req.headers['Range'] = 'bytes=$start-';
      final client = http.Client();
      _client = client;
      final res = await client.send(req);
      if (res.statusCode != 200 && res.statusCode != 206) {
        _client = null;
        _state = UpdateDownloadState(
          status: UpdateDownloadStatus.failed,
          bytes: start,
          total: total,
          path: file.path,
          versionCode: versionCode,
          error: 'رد السيرفر ${res.statusCode}',
        );
        return;
      }
      final append = start > 0 && res.statusCode == 206;
      if (!append) start = 0;
      final raf = await file.open(mode: append ? FileMode.append : FileMode.write);
      var written = start;
      final expectedTotal = total > 0 ? total : res.contentLength ?? 0;
      try {
        await for (final chunk in res.stream) {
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
        _client = null;
      }
      if (_cancelled) return;
      if (_paused) {
        _state = UpdateDownloadState(
          status: UpdateDownloadStatus.paused,
          bytes: written,
          total: expectedTotal,
          path: file.path,
          versionCode: versionCode,
        );
        return;
      }
      // التحقق قبل ما نعتبر التنزيل مكتمل: الحجم والبصمة من مستند التحديث.
      final v = await UpdateVerifier.verify(
        path: file.path,
        expectedSize: _expectedSize,
        expectedSha256: _expectedSha256,
      );
      if (!v.ok) {
        try {
          await file.delete();
        } catch (_) {}
        _state = UpdateDownloadState(
          status: UpdateDownloadStatus.failed,
          bytes: 0,
          total: expectedTotal,
          path: file.path,
          versionCode: versionCode,
          error: v.reason,
        );
        return;
      }
      _state = UpdateDownloadState(
        status: UpdateDownloadStatus.completed,
        bytes: written,
        total: expectedTotal,
        path: file.path,
        versionCode: versionCode,
      );
    } catch (e) {
      _client = null;
      if (_cancelled) return;
      _state = UpdateDownloadState(
        status: _paused ? UpdateDownloadStatus.paused : UpdateDownloadStatus.failed,
        bytes: _state.bytes,
        total: _state.total,
        path: file.path,
        versionCode: versionCode,
        error: _paused ? null : 'تعذر إكمال التنزيل',
      );
    }
  }
}
