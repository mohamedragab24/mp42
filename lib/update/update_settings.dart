import 'dart:convert';
import 'dart:io';

/// إعدادات التحديث المحلية (ملف ٣ §7.6 و§8).
///
/// §8: بيانات التطبيق بتتخزن في %LOCALAPPDATA%\Fahemt — مش جوه مجلد التثبيت،
/// عشان التحديث ما يمسحهاش، وإلغاء التثبيت يمسحها من غير بقايا.
class UpdateSettings {
  static const String _dirName = 'Fahemt';
  static const String _fileName = 'update_state.json';

  static File get _file {
    final base = Platform.environment['LOCALAPPDATA'];
    final dir = (base == null || base.isEmpty)
        ? Directory('${Directory.systemTemp.path}\\fahemt')
        : Directory('$base\\$_dirName');
    return File('${dir.path}\\$_fileName');
  }

  static Map<String, dynamic> _read() {
    try {
      final f = _file;
      if (!f.existsSync()) return <String, dynamic>{};
      final raw = f.readAsStringSync();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static void _write(Map<String, dynamic> data) {
    try {
      final f = _file;
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode(data));
    } catch (_) {
      // التخزين المحلي مش حرج: لو فشل، التطبيق يكمّل من غير تأجيل محفوظ.
    }
  }

  /// «بعدين»: اقفل الإشعار، ورجّعه بعد ٢٤ ساعة أو عند إعادة التشغيل الجاية (§7.6).
  static DateTime? get postponedUntil {
    final v = _read()['postponedUntil'];
    if (v is! String) return null;
    return DateTime.tryParse(v);
  }

  static void postpone({Duration duration = const Duration(hours: 24)}) {
    final data = _read();
    data['postponedUntil'] = DateTime.now().add(duration).toUtc().toIso8601String();
    _write(data);
  }

  static void clearPostpone() {
    final data = _read();
    data.remove('postponedUntil');
    _write(data);
  }

  /// «متجاهل الإصدار ده»: خزّنه محليًا، ومترجّعش لنفس الإصدار تاني (§7.6).
  static String? get skippedVersion {
    final v = _read()['skippedVersion'];
    return v is String && v.isNotEmpty ? v : null;
  }

  static void skipVersion(String version) {
    final data = _read();
    data['skippedVersion'] = version;
    _write(data);
  }

  static bool isSkipped(String version) => skippedVersion == version;

  /// التحديث الإجباري (`criticalUpdate="1"`) مفيش فيه «بعدين» ولا «متجاهل الإصدار ده».
  static bool isPostponed() {
    final until = postponedUntil;
    if (until == null) return false;
    return DateTime.now().toUtc().isBefore(until.toUtc());
  }
}
