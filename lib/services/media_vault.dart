import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'dpapi.dart';

/// خطأ في الخزنة المشفّرة.
class MediaVaultException implements Exception {
  const MediaVaultException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// الخزنة المشفّرة لملفات التحميل (ملف ٣ — DSK-02).
///
/// الملف اللي بيتنزّل على ويندوز ما بيتخزّنش MP4 خام: بيتشفّر جزء جزء (كل جزء
/// ٤ ميجا) بمفتاح DPAPI مربوط بحساب ويندوز على الجهاز ده، وبيتكتب بامتداد
/// `.fmv` من غير أي علامة MP4. النتيجة:
///  - فتح الملف بأي مشغّل أو hex editor: مفيش MP4 صالح.
///  - نسخ الملف لجهاز تاني أو لحساب ويندوز تاني: DPAPI ما بيفكّش التشفير.
///  - التشغيل جوه التطبيق: بيفكّ لجزء مؤقت وقت التشغيل بس، وبيتمسح بعدها.
///
/// المفتاح مش مخزّن في أي ملف: DPAPI بيشتقّه من حساب ويندوز (CryptProtectData)
/// وده نفس الطريق اللي `dpapi.dart` بيستخدمه لملف الجلسة.
class MediaVault {
  MediaVault._();

  /// توقيع الصيغة: FMV1.
  static const List<int> magic = <int>[0x46, 0x4D, 0x56, 0x31];

  /// نسخة الصيغة الحالية.
  static const int formatVersion = 1;

  /// حجم الجزء قبل التشفير (٤ ميجا).
  static const int chunkSize = 4 * 1024 * 1024;

  /// امتداد الملف المشفّر.
  static const String extension = '.fmv';

  static bool get supported => Platform.isWindows && Dpapi.isAvailable;

  static bool isVaultPath(String path) => path.toLowerCase().endsWith(extension);

  /// بيشفّر [source] ويكتب الناتج في [target] (وبيسيب المصدر زي ما هو).
  static Future<File> seal({required File source, required File target}) async {
    if (!supported) {
      throw const MediaVaultException('التشفير مش متاح على النظام ده.');
    }
    if (!await source.exists()) {
      throw const MediaVaultException('الملف المطلوب تشفيره مش موجود.');
    }
    final out = await target.open(mode: FileMode.write);
    try {
      await out.writeFrom(Uint8List.fromList(magic));
      await out.writeFrom(Uint8List.fromList(<int>[formatVersion]));
      final raf = await source.open();
      try {
        final total = await source.length();
        var offset = 0;
        while (offset < total) {
          final want = total - offset;
          final len = want > chunkSize ? chunkSize : want;
          final plain = await raf.read(len);
          if (plain.isEmpty) break;
          final blob = Dpapi.protect(Uint8List.fromList(plain));
          final header = ByteData(4)..setUint32(0, blob.length, Endian.little);
          await out.writeFrom(header.buffer.asUint8List());
          await out.writeFrom(blob);
          offset += plain.length;
        }
      } finally {
        await raf.close();
      }
      await out.flush();
    } finally {
      await out.close();
    }
    return target;
  }

  /// بيفكّ تشفير [vault] ويكتب الملف الصالح في [target].
  static Future<File> open({required File vault, required File target}) async {
    if (!supported) {
      throw const MediaVaultException('التشفير مش متاح على النظام ده.');
    }
    final raf = await vault.open();
    final out = await target.open(mode: FileMode.write);
    try {
      final head = await raf.read(magic.length + 1);
      if (head.length < magic.length + 1) {
        throw const MediaVaultException('الملف المشفّر تالف.');
      }
      for (var i = 0; i < magic.length; i++) {
        if (head[i] != magic[i]) throw const MediaVaultException('الملف المشفّر تالف.');
      }
      if (head[magic.length] != formatVersion) {
        throw const MediaVaultException('نسخة ملف مشفّر غير مدعومة.');
      }
      while (true) {
        final header = await raf.read(4);
        if (header.length < 4) break;
        final len = ByteData.sublistView(header).getUint32(0, Endian.little);
        if (len == 0 || len > chunkSize + 4096) {
          throw const MediaVaultException('الملف المشفّر تالف.');
        }
        final blob = await raf.read(len);
        if (blob.length != len) throw const MediaVaultException('الملف المشفّر تالف.');
        final plain = Dpapi.unprotect(blob);
        if (plain == null) {
          throw const MediaVaultException(
            'الملف المشفّر مش بيتفك على الجهاز أو الحساب ده. نزّل الدرس تاني من التطبيق.',
          );
        }
        await out.writeFrom(plain);
      }
      await out.flush();
    } finally {
      await raf.close();
      await out.close();
    }
    return target;
  }

  /// مجلد التشغيل المؤقت اللي بيتفك فيه الملف وقت المشاهدة.
  static Future<Directory> playbackDir() async {
    final root = await getApplicationSupportDirectory();
    final d = Directory('${root.path}/playback');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// بيمسح نسخ التشغيل المؤقتة (بتتنادى عند إغلاق المشغل وعند بدء التطبيق).
  static Future<void> clearPlaybackCache() async {
    try {
      final d = await playbackDir();
      await for (final e in d.list()) {
        try {
          if (e is File) await e.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}
