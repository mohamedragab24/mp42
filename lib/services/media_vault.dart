import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import 'vault_key_wrap.dart';

/// خطأ في الخزنة المشفّرة.
class MediaVaultException implements Exception {
  const MediaVaultException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// الخزنة المشفّرة لملفات التحميل (ملف ٣ — DSK-02).
///
/// التصميم زي ما الملف بيقول:
///  - مفتاح عشوائي ٣٢ بايت **لكل ملف**، مغلّف بمفتاح الجهاز (DPAPI على ويندوز،
///    AndroidKeyStore على أندرويد) ومخزّن في رأس الملف.
///  - المحتوى مشفّر AES-256-GCM، وكل جزء (٤ ميجا) له nonce عشوائي ١٢ بايت
///    و MAC ١٦ بايت.
///  - امتداد الملف `.fmv`، ومفيش أي علامة MP4.
/// النتيجة: نسخ الملف لجهاز أو حساب تاني ما بيفكّش (DPAPI)، والتشغيل جوه
/// التطبيق بيفكّ لنسخة مؤقتة وقت المشاهدة بس.
class MediaVault {
  MediaVault._();

  /// توقيع الصيغة: FMV1.
  static const List<int> magic = <int>[0x46, 0x4D, 0x56, 0x31];

  /// نسخة الصيغة: ٢ = AES-256-GCM بمفتاح لكل ملف.
  static const int formatVersion = 2;

  /// حجم الجزء قبل التشفير (٤ ميجا).
  static const int chunkSize = 4 * 1024 * 1024;

  /// طول الـnonce وطول الـMAC لـAES-GCM.
  static const int nonceLength = 12;
  static const int macLength = 16;

  /// امتداد الملف المشفّر.
  static const String extension = '.fhm';

  /// امتداد النسخة القديمة (1.1.142) — بنقبلها عشان التحميلات القديمة تفتح.
  static const String legacyExtension = '.fmv';

  static final AesGcm _aead = AesGcm.with256bits();

  /// A-05: التشفير متاح على ويندوز (DPAPI) وأندرويد (AndroidKeyStore).
  static final VaultKeyWrap _wrap = vaultKeyWrap;

  static bool get supported => _wrap.available;

  static bool isVaultPath(String path) {
    final p = path.toLowerCase();
    return p.endsWith(extension) || p.endsWith(legacyExtension);
  }

  /// مفتاح جديد عشوائي ٣٢ بايت لكل ملف.
  static Future<Uint8List> _newKeyBytes() async {
    final key = await _aead.newSecretKey();
    final bytes = await key.extractBytes();
    return Uint8List.fromList(bytes);
  }

  /// بيشفّر [source] ويكتب الناتج في [target] (وبيسيب المصدر زي ما هو).
  static Future<File> seal({required File source, required File target}) async {
    if (!supported) {
      throw const MediaVaultException('التشفير مش متاح على النظام ده.');
    }
    if (!await source.exists()) {
      throw const MediaVaultException('الملف المطلوب تشفيره مش موجود.');
    }
    final keyBytes = await _newKeyBytes();
    final key = SecretKey(keyBytes);
    // المفتاح بيتخزّن مغلّف بمفتاح الجهاز (DPAPI على ويندوز، Keystore على أندرويد) في رأس الملف.
    final wrappedKey = await _wrap.wrap(keyBytes);
    final rnd = Random.secure();

    final out = await target.open(mode: FileMode.write);
    try {
      await out.writeFrom(Uint8List.fromList(magic));
      await out.writeFrom(Uint8List.fromList(<int>[formatVersion]));
      final keyHeader = ByteData(4)..setUint32(0, wrappedKey.length, Endian.little);
      await out.writeFrom(keyHeader.buffer.asUint8List());
      await out.writeFrom(wrappedKey);

      final raf = await source.open();
      try {
        final total = await source.length();
        var offset = 0;
        while (offset < total) {
          final want = total - offset;
          final len = want > chunkSize ? chunkSize : want;
          final plain = await raf.read(len);
          if (plain.isEmpty) break;
          final nonce = Uint8List.fromList(List<int>.generate(nonceLength, (_) => rnd.nextInt(256)));
          final box = await _aead.encrypt(plain, secretKey: key, nonce: nonce);
          final mac = box.mac.bytes;
          final header = ByteData(4)..setUint32(0, box.cipherText.length, Endian.little);
          await out.writeFrom(nonce);
          await out.writeFrom(header.buffer.asUint8List());
          await out.writeFrom(box.cipherText);
          await out.writeFrom(Uint8List.fromList(mac));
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
        throw const MediaVaultException('نسخة ملف مشفّر قديمة — نزّل الدرس تاني من التطبيق.');
      }
      final keyHeader = await raf.read(4);
      if (keyHeader.length < 4) throw const MediaVaultException('الملف المشفّر تالف.');
      final keyLen = ByteData.sublistView(keyHeader).getUint32(0, Endian.little);
      if (keyLen == 0 || keyLen > 8192) throw const MediaVaultException('الملف المشفّر تالف.');
      final wrappedKey = await raf.read(keyLen);
      if (wrappedKey.length != keyLen) throw const MediaVaultException('الملف المشفّر تالف.');
      final keyBytes = await _wrap.unwrap(wrappedKey);
      if (keyBytes == null) {
        throw const MediaVaultException(
          'الملف المشفّر مش بيتفك على الجهاز أو الحساب ده. نزّل الدرس تاني من التطبيق.',
        );
      }
      final key = SecretKey(keyBytes);

      while (true) {
        final nonce = await raf.read(nonceLength);
        if (nonce.length < nonceLength) break;
        final header = await raf.read(4);
        if (header.length < 4) throw const MediaVaultException('الملف المشفّر تالف.');
        final len = ByteData.sublistView(header).getUint32(0, Endian.little);
        if (len == 0 || len > chunkSize + 4096) throw const MediaVaultException('الملف المشفّر تالف.');
        final cipher = await raf.read(len);
        if (cipher.length != len) throw const MediaVaultException('الملف المشفّر تالف.');
        final mac = await raf.read(macLength);
        if (mac.length != macLength) throw const MediaVaultException('الملف المشفّر تالف.');
        final box = SecretBox(cipher, nonce: nonce, mac: Mac(mac));
        List<int> plain;
        try {
          plain = await _aead.decrypt(box, secretKey: key);
        } catch (_) {
          throw const MediaVaultException('الملف المشفّر تالف أو اتعدّل.');
        }
        await out.writeFrom(Uint8List.fromList(plain));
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

  /// بيمسح نسخ التشغيل المؤقتة.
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
