import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'media_vault.dart';

/// تنزيل الفيديوهات للتشغيل أوفلاين (بند 7):
/// تُحفظ في مجلد التطبيق الخاص لكل حساب، وتظهر في شاشة «التحميلات».
/// تسجيلات الجلسات الإدارية لا تُنزَّل (لا يوجد لها زر تنزيل أصلًا).
///
/// ملف ٣:
///  - DSK-01: مكان التخزين على ويندوز بقى مجلد دعم التطبيق (Application Support)
///    مش `Documents`، والتحميلات القديمة بتتنقل من `Documents/downloads/<uid>`
///    مرة واحدة عند أول فتح وبعدها المجلد القديم بيتمسح.
///  - DSK-02: الملف بيتخزّن مشفّر (`MediaVault`، امتداد `.fmv`)، والتشغيل بيفكّه
///    لمجلد مؤقت وقت المشاهدة بس.
///  - DSK-08: عنصر التحميل بقى شايل تاريخ انتهاء الصلاحية، و`purgeExpired` بيمسح
///    المنتهي وغير المشترى.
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

  bool get encrypted => MediaVault.isVaultPath(filePath);

  bool get expired {
    if (expiresAtMs <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch >= expiresAtMs;
  }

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

  /// جذر التخزين: مساحة التطبيق الداخلية (Application Support) على كل المنصات —
  /// مش مجلد المستخدم العام. (ويندوز: DSK-01 · أندرويد: AND-13)
  Future<Directory> _root() async => getApplicationSupportDirectory();

  Future<Directory> _dir(String uid) async {
    final root = await _root();
    // D-01: على ويندوز المجلد `media/{uid}` جوه مجلد دعم التطبيق، والموبايل
    // بيفضل `downloads/{uid}` زي ما هو.
    final sub = Platform.isWindows ? 'media' : 'downloads';
    final d = Directory('${root.path}/$sub/$uid');
    if (!await d.exists()) await d.create(recursive: true);
    await _migrateLegacy(uid, d);
    return d;
  }

  /// DSK-01: نقل تحميلات النسخ القديمة من `Documents/downloads/<uid>` لمكان
  /// التخزين الجديد مرة واحدة، ومسح المجلد القديم بالكامل.
  Future<void> _migrateLegacy(String uid, Directory target) async {
    if (!Platform.isWindows) return;
    // D-01: مكانين قديمين — Documents/downloads (قبل ملف ٣) و
    // <Application Support>/downloads (نسخة 1.1.142).
    final legacyDirs = <Directory>[];
    try {
      legacyDirs.add(Directory('${(await getApplicationDocumentsDirectory()).path}/downloads/$uid'));
    } catch (_) {}
    try {
      legacyDirs.add(Directory('${(await getApplicationSupportDirectory()).path}/downloads/$uid'));
    } catch (_) {}
    for (final legacy in legacyDirs) {
      try {
        if (!await legacy.exists()) continue;
        await for (final e in legacy.list()) {
          if (e is! File) continue;
          final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
          if (name.isEmpty) continue;
          final dest = File('${target.path}/$name');
          if (await dest.exists()) {
            // الملف الجديد أحدث: بنسيب نسخة المكان الجديد ونمسح القديمة.
            await e.delete();
            continue;
          }
          await e.rename(dest.path);
        }
        await legacy.delete(recursive: true);
      } catch (_) {
        // فشل النقل مش بيمنع التنزيل — بنكمل بالمكان الجديد.
      }
    }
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
    // A-13: تحميل صلاحيته خلصت بيتمسح ويرجع null (لازم تنزيل تاني).
    if (item.expiresAtMs > 0 && DateTime.now().millisecondsSinceEpoch >= item.expiresAtMs) {
      try {
        final f = File(item.filePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      idx.remove(key);
      await _saveIndex(uid, idx);
      return null;
    }
    return await File(item.filePath).exists() ? item : null;
  }

  static String _extOf(String url) {
    // D-01: امتداد غير معروف للميديا على ويندوز — مش فيديو ظاهر للمستخدم.
    if (Platform.isWindows) return '.fhm';
    try {
      final p = Uri.parse(url).path.toLowerCase();
      final m = RegExp(r'\.(mp4|webm|mkv|mov|m4v)$').firstMatch(p);
      if (m != null) return m.group(0)!;
    } catch (_) {}
    return '.mp4';
  }

  /// ينزّل الفيديو مع نسبة تقدم (0..1). يرمي Exception عند الفشل.
  ///
  /// [expiresAtMs] هو تاريخ انتهاء صلاحية الكورس وقت التنزيل (DSK-08) عشان
  /// التحميل يتمسح لوحده لما الصلاحية تخلص.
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

      // DSK-02: على ويندوز الملف بيتخزّن مشفّر بامتداد .fmv، والمصدر الخام بيتمسح.
      String storedPath;
      if (MediaVault.supported) {
        final sealed = File('${dir.path}/$safe${MediaVault.extension}');
        if (await sealed.exists()) await sealed.delete();
        await MediaVault.seal(source: tmp, target: sealed);
        await tmp.delete();
        final legacyPlain = File('${dir.path}/$safe${_extOf(url)}');
        if (await legacyPlain.exists()) await legacyPlain.delete();
        storedPath = sealed.path;
      } else {
        final out = File('${dir.path}/$safe${_extOf(url)}');
        if (await out.exists()) await out.delete();
        await tmp.rename(out.path);
        storedPath = out.path;
      }

      final item = DownloadItem(
        key: key,
        kind: kind,
        refId: refId,
        title: title,
        filePath: storedPath,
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

  /// DSK-02: بيفتح ملف التحميل للتشغيل. لو مشفّر بيفكّه لنسخة مؤقتة وبيرجّعها،
  /// والمشغل بيمسحها بعد ما يقفل (`clearPlaybackCache`).
  Future<File> openForPlayback(String uid, String key) async {
    final item = await find(uid, key);
    if (item == null) {
      throw const MediaVaultException('التحميل مش موجود على الجهاز.');
    }
    final f = File(item.filePath);
    if (!MediaVault.isVaultPath(item.filePath)) return f;
    final dir = await MediaVault.playbackDir();
    final out = File('${dir.path}/${key.replaceAll(':', '_')}.mp4');
    if (await out.exists()) await out.delete();
    return MediaVault.open(vault: f, target: out);
  }

  /// DSK-08: بيمسح التحميلات اللي صلاحيتها خلصت أو الكورس بقى مش مشترى.
  ///
  /// [entitledCourseIds] لازم تكون جاية من السيرفر بنجاح (مش من كاش فاشل)،
  /// عشان ما نمسحش تحميلات مشروعها شغّال.
  Future<int> purgeExpired(String uid, {Set<String>? entitledCourseIds}) async {
    final idx = await _index(uid);
    final now = DateTime.now().millisecondsSinceEpoch;
    final remove = <String>[];
    for (final entry in idx.entries) {
      final v = entry.value;
      if (v is! Map) continue;
      final item = DownloadItem.fromMap(v);
      final expired = item.expiresAtMs > 0 && now >= item.expiresAtMs;
      final ids = entitledCourseIds;
      final notEntitled = ids != null && item.kind == 'course' && !ids.contains(item.refId);
      if (expired || notEntitled) remove.add(entry.key);
    }
    for (final k in remove) {
      final v = idx[k];
      if (v is Map) {
        try {
          final f = File((v['filePath'] ?? '').toString());
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      idx.remove(k);
    }
    if (remove.isNotEmpty) await _saveIndex(uid, idx);
    return remove.length;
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
