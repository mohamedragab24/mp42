import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// تنزيل الفيديوهات للتشغيل أوفلاين (بند 7):
/// تُحفظ في مجلد التطبيق الخاص لكل حساب، وتظهر في شاشة «التحميلات».
/// تسجيلات الجلسات الإدارية لا تُنزَّل (لا يوجد لها زر تنزيل أصلًا).
class DownloadItem {
  final String key; // course:<courseId>:<lessonId> أو group:<groupId>:<videoId>
  final String kind; // course | group
  final String refId; // courseId أو groupId
  final String title;
  final String filePath;
  final int sizeBytes;
  final int downloadedAtMs;
  /// AND-10/AND-13: آخر لحظة مسموح فيها بالملف (من صلاحية الكورس). 0 = مفتوح.
  final int expiresAtMs;

  const DownloadItem({
    required this.key,
    required this.kind,
    required this.refId,
    required this.title,
    required this.filePath,
    required this.sizeBytes,
    required this.downloadedAtMs,
    this.expiresAtMs = 0,
  });

  Map<String, dynamic> toMap() => {
        'key': key,
        'kind': kind,
        'refId': refId,
        'title': title,
        'filePath': filePath,
        'sizeBytes': sizeBytes,
        'downloadedAtMs': downloadedAtMs,
        'expiresAtMs': expiresAtMs,
      };

  factory DownloadItem.fromMap(Map m) => DownloadItem(
        key: (m['key'] ?? '').toString(),
        kind: (m['kind'] ?? '').toString(),
        refId: (m['refId'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        filePath: (m['filePath'] ?? '').toString(),
        sizeBytes: (m['sizeBytes'] is num) ? (m['sizeBytes'] as num).toInt() : 0,
        downloadedAtMs: (m['downloadedAtMs'] is num) ? (m['downloadedAtMs'] as num).toInt() : 0,
        expiresAtMs: (m['expiresAtMs'] is num) ? (m['expiresAtMs'] as num).toInt() : 0,
      );

  bool get expired => expiresAtMs > 0 && DateTime.now().millisecondsSinceEpoch >= expiresAtMs;

  String get sizeLabel {
    if (sizeBytes <= 0) return '';
    final mb = sizeBytes / (1024 * 1024);
    return mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} جيجا' : '${mb.toStringAsFixed(0)} ميجا';
  }
}

class DownloadService {
  DownloadService._();
  static final DownloadService instance = DownloadService._();

  static String keyForCourse(String courseId, String lessonId) => 'course:$courseId:$lessonId';
  static String keyForGroup(String groupId, String videoId) => 'group:$groupId:$videoId';

  /// AND-13: التخزين في مساحة التطبيق الداخلية (Application Support) مش
  /// مجلد المستخدم العام، وبيتمسح مع الخروج وانتهاء الصلاحية.
  Future<Directory> _dir(String uid) async {
    final root = await getApplicationSupportDirectory();
    final d = Directory('${root.path}/downloads/$uid');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Map<String, dynamic>> _index(String uid) async {
    final f = File('${(await _dir(uid)).path}/index.json');
    if (!await f.exists()) return <String, dynamic>{};
    try {
      return Map<String, dynamic>.from(jsonDecode(await f.readAsString()));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _saveIndex(String uid, Map<String, dynamic> idx) async {
    final f = File('${(await _dir(uid)).path}/index.json');
    await f.writeAsString(jsonEncode(idx), flush: true);
  }

  Future<List<DownloadItem>> list(String uid) async {
    final idx = await _index(uid);
    final out = <DownloadItem>[];
    for (final v in idx.values) {
      if (v is! Map) continue;
      final item = DownloadItem.fromMap(v);
      if (await File(item.filePath).exists()) out.add(item);
    }
    out.sort((a, b) => b.downloadedAtMs.compareTo(a.downloadedAtMs));
    return out;
  }

  Future<DownloadItem?> find(String uid, String key) async {
    final idx = await _index(uid);
    final v = idx[key];
    if (v is! Map) return null;
    final item = DownloadItem.fromMap(v);
    return await File(item.filePath).exists() ? item : null;
  }

  static String _extOf(String url) {
    try {
      final p = Uri.parse(url).path.toLowerCase();
      final m = RegExp(r'\.(mp4|webm|mkv|mov|m4v)$').firstMatch(p);
      if (m != null) return m.group(0)!;
    } catch (_) {}
    return '.mp4';
  }

  /// ينزّل الفيديو مع نسبة تقدم (0..1). يرمي Exception عند الفشل.
  Future<DownloadItem> download({
    required String uid,
    required String key,
    required String kind,
    required String refId,
    required String title,
    required String url,
    int expiresAtMs = 0,
    void Function(double)? onProgress,
  }) async {
    final dir = await _dir(uid);
    final safe = key.replaceAll(':', '_');
    final tmp = File('${dir.path}/$safe.part');
    if (await tmp.exists()) await tmp.delete();
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('فشل التنزيل (${res.statusCode})');
      final total = res.contentLength ?? 0;
      var got = 0;
      final sink = tmp.openWrite();
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      final out = File('${dir.path}/$safe${_extOf(url)}');
      if (await out.exists()) await out.delete();
      await tmp.rename(out.path);
      final item = DownloadItem(
        key: key,
        kind: kind,
        refId: refId,
        title: title,
        filePath: out.path,
        sizeBytes: got,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
        expiresAtMs: expiresAtMs,
      );
      final idx = await _index(uid);
      idx[key] = item.toMap();
      await _saveIndex(uid, idx);
      return item;
    } catch (_) {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  /// A-16: تسجيل ملف محلي (PDF) في قائمة التحميلات من غير تنزيل تاني.
  Future<DownloadItem> registerFile({
    required String uid,
    required String key,
    required String kind,
    required String refId,
    required String title,
    required File file,
  }) async {
    final size = await file.exists() ? await file.length() : 0;
    final item = DownloadItem(
      key: key,
      kind: kind,
      refId: refId,
      title: title,
      filePath: file.path,
      sizeBytes: size,
      downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final idx = await _index(uid);
    idx[key] = item.toMap();
    await _saveIndex(uid, idx);
    return item;
  }

  /// AND-13: مسح الملفات المنتهية الصلاحية (بيتنادى قبل التشغيل وفي شاشة التحميلات).
  Future<int> purgeExpired(String uid) async {
    final idx = await _index(uid);
    var removed = 0;
    for (final k in idx.keys.toList()) {
      final v = idx[k];
      if (v is! Map) continue;
      final item = DownloadItem.fromMap(v);
      if (!item.expired) continue;
      try {
        final f = File(item.filePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      idx.remove(k);
      removed++;
    }
    if (removed > 0) await _saveIndex(uid, idx);
    return removed;
  }

  /// AND-13: مسح كل تنزيلات الحساب (الخروج من الحساب أو انتهاء الصلاحية).
  Future<void> purgeAll(String uid) async {
    try {
      final d = await _dir(uid);
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> delete(String uid, String key) async {
    final idx = await _index(uid);
    final v = idx[key];
    if (v is Map) {
      final f = File((v['filePath'] ?? '').toString());
      if (await f.exists()) await f.delete();
    }
    idx.remove(key);
    await _saveIndex(uid, idx);
  }
}
