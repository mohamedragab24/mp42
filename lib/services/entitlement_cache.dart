import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api_functions.dart';

/// AND-10: كاش صلاحيات محلي للمحتوى المشترى — عشان الوضع الأوفلاين يتأكد إن
/// المستخدم لسه من حقه يشغّل الملف، من غير ما يفتح الشاشة على أي ملف.
///
/// - بيتحدّث من `getMyPurchasedCourseIds` (كل كورس + انتهاء صلاحيته).
/// - أقدم من 7 أيام = غير صالح (لازم اتصال قبل التشغيل).
/// - بيتمسح مع الخروج (زي التنزيلات).
class EntitlementCache {
  EntitlementCache._();
  static final EntitlementCache instance = EntitlementCache._();

  static const String _kMap = 'entitlement_map_v1';
  static const String _kSavedAt = 'entitlement_saved_at_v1';
  static const Duration maxAge = Duration(days: 7);

  Map<String, int> _map = const {};
  int _savedAtMs = 0;
  bool _loaded = false;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final sp = await SharedPreferences.getInstance();
    _savedAtMs = sp.getInt(_kSavedAt) ?? 0;
    final raw = sp.getString(_kMap);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _map = decoded.map((k, v) => MapEntry(k.toString(), v is num ? v.toInt() : int.tryParse('$v') ?? 0));
        }
      } catch (_) {}
    }
    _loaded = true;
  }

  /// يسحب الصلاحيات من السيرفر ويحفظها محليًا. بيرجع false لو مفيش شبكة.
  Future<bool> refresh() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyPurchasedCourseIds')
          .call<Map<String, dynamic>>({});
      final d = res.data;
      final map = <String, int>{};
      void take(Object? raw) {
        if (raw is List) {
          for (final e in raw) {
            if (e is String) {
              map[e] = 0;
            } else if (e is Map) {
              final id = (e['courseId'] ?? e['id'] ?? '').toString();
              if (id.isEmpty) continue;
              final exp = e['expiresAtMs'] ?? e['expiresAt'] ?? 0;
              map[id] = exp is num ? exp.toInt() : int.tryParse('$exp') ?? 0;
            }
          }
        } else if (raw is Map) {
          raw.forEach((k, v) {
            map[k.toString()] = v is num ? v.toInt() : int.tryParse('$v') ?? 0;
          });
        }
      }

      take(d['courseIds']);
      take(d['courses']);
      take(d['items']);
      if (map.isEmpty) take(d['ids']);
      _map = map;
      _savedAtMs = DateTime.now().millisecondsSinceEpoch;
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kMap, jsonEncode(_map));
      await sp.setInt(_kSavedAt, _savedAtMs);
      _loaded = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  bool get stale {
    if (_savedAtMs <= 0) return true;
    return DateTime.now().millisecondsSinceEpoch - _savedAtMs > maxAge.inMilliseconds;
  }

  /// نتيجة التحقق: entitled / expired / unknown (كاش قديم أو الكورس مش متسجل).
  Future<String> verdict(String courseId) async {
    await _ensureLoaded();
    if (stale) return 'unknown';
    final exp = _map[courseId];
    if (exp == null) return 'unknown';
    if (exp > 0 && DateTime.now().millisecondsSinceEpoch >= exp) return 'expired';
    return 'entitled';
  }

  Future<void> clear() async {
    _map = const {};
    _savedAtMs = 0;
    _loaded = true;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kMap);
    await sp.remove(_kSavedAt);
  }
}
