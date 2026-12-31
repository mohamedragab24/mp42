import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'media_vault.dart';

/// A-05 مرحلة تانية: بثّ التحميلات المشفّرة على 127.0.0.1.
///
/// قبل كده كان التطبيق بيفكّ الملف لنسخة mp4 مؤقتة على القرص عشان يشغّله.
/// هنا بقى: سيرفر HTTP محلي على `127.0.0.1` بميناء عشوائي، بيقرأ الخزنة
/// ويفكّها جزء جزء وقت الطلب، وبيرجّع 206 Range زي أي سيرفر فيديو عادي —
/// فالمشغل بيشغّل وبيقدّم ويرجّع من غير أي نسخة صالحة على القرص.
class VaultStreamServer {
  VaultStreamServer._();

  static final VaultStreamServer instance = VaultStreamServer._();

  HttpServer? _server;
  final Map<String, File> _tokens = <String, File>{};
  int _refs = 0;

  bool get running => _server != null;

  /// بيسجّل [vault] ويرجّع رابط محلي جاهز للمشغل.
  Future<Uri> serve(File vault) async {
    final server = _server ?? await _bind();
    final rnd = Random.secure();
    final token = List<String>.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    _tokens[token] = vault;
    _refs++;
    return Uri.parse('http://127.0.0.1:${server.port}/stream/$token.mp4');
  }

  /// بينادي عليها المشغل لما يقفل؛ آخر واحد بيقفل السيرفر.
  Future<void> release() async {
    if (_refs > 0) _refs--;
    if (_refs > 0) return;
    final s = _server;
    _server = null;
    _tokens.clear();
    try {
      await s?.close(force: true);
    } catch (_) {}
  }

  Future<HttpServer> _bind() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0, shared: false);
    s.autoCompress = false;
    _server = s;
    s.listen(_handle, onError: (_) {});
    return s;
  }

  Future<void> _handle(HttpRequest req) async {
    VaultReader? reader;
    try {
      final segs = req.uri.pathSegments;
      final raw = segs.length >= 2 ? segs[1] : '';
      final token = raw.endsWith('.mp4') ? raw.substring(0, raw.length - 4) : raw;
      final vault = _tokens[token];
      if (vault == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      reader = await VaultReader.openFile(vault);
      final total = reader.length;
      var start = 0;
      var end = total - 1;
      var partial = false;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.startsWith('bytes=')) {
        final spec = range.substring(6).split(',').first.trim();
        final dash = spec.indexOf('-');
        if (dash >= 0) {
          final a = spec.substring(0, dash).trim();
          final b = spec.substring(dash + 1).trim();
          if (a.isEmpty && b.isNotEmpty) {
            final n = int.tryParse(b) ?? 0;
            start = total - n;
            if (start < 0) start = 0;
          } else {
            start = int.tryParse(a) ?? 0;
            if (b.isNotEmpty) end = int.tryParse(b) ?? (total - 1);
          }
          partial = true;
          if (end > total - 1) end = total - 1;
          if (start > end || start >= total) {
            req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
            await req.response.close();
            return;
          }
        }
      }
      final res = req.response;
      res.headers.contentType = ContentType('video', 'mp4');
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (partial) {
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }
      res.headers.contentLength = end - start + 1;
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      const step = MediaVault.chunkSize;
      var pos = start;
      while (pos <= end) {
        final stop = pos + step - 1 > end ? end : pos + step - 1;
        final bytes = await reader.read(pos, stop);
        if (bytes.isEmpty) break;
        res.add(bytes);
        await res.flush();
        pos = stop + 1;
      }
      await res.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    } finally {
      await reader?.close();
    }
  }
}
