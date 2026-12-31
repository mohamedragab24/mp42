import 'dart:convert';
import 'dart:io' show Platform;

import 'package:shared_preferences/shared_preferences.dart';

import 'api_functions.dart';
import 'desktop_actions_service.dart';

/// تصنيفات فهمت الموحدة — المصدر الوحيد هو دالة السيرفر `getCategories`.
///
/// ممنوع أي جدول تصنيفات مكتوب في التطبيق: الويب وأندرويد وويندوز كلهم
/// بيقروا من نفس الدالة. الشكل:
/// `{ok, version, groups:[{id, name, options:[{id, label, path, freeText?}]}]}`
class CategoryOption {
  final String id;
  final String label;
  final String path;
  final bool freeText;

  const CategoryOption({
    required this.id,
    required this.label,
    required this.path,
    this.freeText = false,
  });

  factory CategoryOption.fromMap(Map m) {
    final label = (m['label'] ?? '').toString();
    final path = (m['path'] ?? '').toString();
    return CategoryOption(
      id: (m['id'] ?? '').toString(),
      label: label.isEmpty ? path : label,
      path: path.isEmpty ? label : path,
      freeText: m['freeText'] == true,
    );
  }
}

class CategoryGroup {
  final String id;
  final String name;
  final List<CategoryOption> options;

  const CategoryGroup({required this.id, required this.name, this.options = const []});

  factory CategoryGroup.fromMap(Map m) {
    final raw = m['options'];
    return CategoryGroup(
      id: (m['id'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      options: raw is List
          ? raw.whereType<Map>().map((e) => CategoryOption.fromMap(e)).where((o) => o.id.isNotEmpty).toList()
          : const <CategoryOption>[],
    );
  }
}

class CategoriesCatalog {
  final int version;
  final List<CategoryGroup> groups;

  const CategoriesCatalog({this.version = 0, this.groups = const []});

  bool get isEmpty => groups.isEmpty;

  factory CategoriesCatalog.fromMap(Map<String, dynamic> m) {
    final raw = m['groups'];
    final groups = raw is List
        ? raw.whereType<Map>().map((e) => CategoryGroup.fromMap(e)).where((g) => g.id.isNotEmpty).toList()
        : <CategoryGroup>[];
    final v = m['version'];
    return CategoriesCatalog(version: v is num ? v.toInt() : 0, groups: groups);
  }

  CategoryGroup? groupById(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  CategoryOption? optionById(String id) {
    for (final g in groups) {
      for (final o in g.options) {
        if (o.id == id) return o;
      }
    }
    return null;
  }

  CategoryOption? option(String groupId, String optionId) {
    for (final g in groups) {
      if (g.id != groupId) continue;
      for (final o in g.options) {
        if (o.id == optionId) return o;
      }
    }
    return null;
  }

  /// مجموعة العنصر (لما يكون معانا معرّف العنصر بس).
  String? groupIdOfOption(String optionId) {
    for (final g in groups) {
      for (final o in g.options) {
        if (o.id == optionId) return g.id;
      }
    }
    return null;
  }

  String pathOf(String groupId, String optionId) => option(groupId, optionId)?.path ?? '';
}

/// كاش واحد في الذاكرة لكل التطبيق، وطلب واحد في المرة حتى لو أكتر من شاشة
/// طلبت في نفس اللحظة. النسخة المحفوظة في SharedPreferences بتخدم الأوفلاين.
class CategoriesService {
  CategoriesService._();
  static final CategoriesService instance = CategoriesService._();

  static const String _prefsKey = 'fahmt_categories_v1';

  CategoriesCatalog _cache = const CategoriesCatalog();
  Future<CategoriesCatalog>? _inflight;

  CategoriesCatalog get cached => _cache;

  Future<CategoriesCatalog> load({bool force = false}) async {
    if (!force && !_cache.isEmpty) return _cache;
    final running = _inflight;
    if (running != null) return running;
    final f = _fetchWithFallback();
    _inflight = f;
    try {
      final c = await f;
      if (!c.isEmpty) _cache = c;
      return _cache;
    } finally {
      _inflight = null;
    }
  }

  Future<CategoriesCatalog> _fetchWithFallback() async {
    try {
      final c = await _fetch();
      if (!c.isEmpty) {
        await _saveCache(c);
        return c;
      }
    } catch (_) {
      // بنكمل على الكاش تحت.
    }
    final saved = await _readCache();
    return saved ?? const CategoriesCatalog();
  }

  Future<CategoriesCatalog> _fetch() async {
    // ويندوز بيمر على مسار سطح المكتب (REST)، وأندرويد على نداء الدالة العادي.
    if (Platform.isWindows) {
      final raw = await DesktopActionsService.instance.call('getCategories');
      return CategoriesCatalog.fromMap(raw);
    }
    final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('getCategories')
        .call<Map<String, dynamic>>({});
    return CategoriesCatalog.fromMap(Map<String, dynamic>.from(res.data));
  }

  Future<void> _saveCache(CategoriesCatalog c) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final data = {
        'version': c.version,
        'groups': [
          for (final g in c.groups)
            {
              'id': g.id,
              'name': g.name,
              'options': [
                for (final o in g.options)
                  {'id': o.id, 'label': o.label, 'path': o.path, if (o.freeText) 'freeText': true},
              ],
            },
        ],
      };
      await sp.setString(_prefsKey, jsonEncode(data));
    } catch (_) {}
  }

  Future<CategoriesCatalog?> _readCache() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final c = CategoriesCatalog.fromMap(Map<String, dynamic>.from(m));
      return c.isEmpty ? null : c;
    } catch (_) {
      return null;
    }
  }

  void clear() => _cache = const CategoriesCatalog();
}

/// اختيار المستخدم من التصنيفات + الحقول اللي بتتحفظ على العنصر
/// (استفهام/كورس/مجموعة).
class CategorySelection {
  const CategorySelection({
    this.groupId = '',
    this.optionId = '',
    this.path = '',
    this.label = '',
    this.otherText = '',
    this.freeText = false,
  });

  final String groupId;
  final String optionId;
  final String path;
  final String label;
  final String otherText;
  final bool freeText;

  bool get isEmpty => optionId.isEmpty;

  /// مكتمل = فيه اختيار، ولو العنصر بياخد نص حر لازم النص يتملى.
  bool get isComplete => optionId.isNotEmpty && (!freeText || otherText.trim().isNotEmpty);

  CategorySelection copyWith({String? otherText}) => CategorySelection(
        groupId: groupId,
        optionId: optionId,
        path: path,
        label: label,
        otherText: otherText ?? this.otherText,
        freeText: freeText,
      );

  CategorySelection withOption({required String groupId, required CategoryOption option}) => CategorySelection(
        groupId: groupId,
        optionId: option.id,
        path: option.path,
        label: option.label,
        freeText: option.freeText,
      );

  /// الحقول المطلوبة في المواصفة + `category` القديم متزامن مع `categoryPath`
  /// عشان أي شاشة قديمة ما تتكسرش.
  Map<String, dynamic> toFields() => {
        'category': path,
        'categoryGroupId': groupId,
        'categoryOptionId': optionId,
        'categoryPath': path,
        if (otherText.trim().isNotEmpty) 'categoryOtherText': otherText.trim(),
        // توافق خلفي مع الفلاتر القديمة اللي بتقرا categorySub/categoryOpt.
        'categorySub': groupId,
        'categoryOpt': optionId,
        if (otherText.trim().isNotEmpty) 'categoryCustom': otherText.trim(),
      };

  static CategorySelection fromMap(Map<String, dynamic> m) {
    final optionId = (m['categoryOptionId'] ?? m['categoryOpt'] ?? '').toString();
    final groupId = (m['categoryGroupId'] ?? m['categorySub'] ?? '').toString();
    final path = (m['categoryPath'] ?? m['category'] ?? '').toString();
    final other = (m['categoryOtherText'] ?? m['categoryCustom'] ?? '').toString();
    return CategorySelection(
      groupId: groupId,
      optionId: optionId,
      path: path,
      label: (m['categoryLabel'] ?? '').toString(),
      otherText: other,
      freeText: other.isNotEmpty,
    );
  }

  /// فلترة عنصر: بالمعرّفات مش بالنص.
  bool matches(Map<String, dynamic> item) {
    if (optionId.isNotEmpty) {
      final itOpt = (item['categoryOptionId'] ?? item['categoryOpt'] ?? '').toString();
      if (itOpt.isNotEmpty) return itOpt == optionId;
      return (item['categoryPath'] ?? item['category'] ?? '').toString() == path;
    }
    if (groupId.isNotEmpty) {
      final itGroup = (item['categoryGroupId'] ?? item['categorySub'] ?? '').toString();
      if (itGroup.isNotEmpty) return itGroup == groupId;
      return (item['category'] ?? '').toString().isNotEmpty;
    }
    return true;
  }
}

/// نص التصنيف للعرض على عنصر محفوظ: المسار الجديد الأول، وبعده النص القديم
/// (بيانات قديمة لسه ما اترحلتش).
String categoryDisplayOf(Map<String, dynamic> m) {
  final path = (m['categoryPath'] ?? '').toString().trim();
  if (path.isNotEmpty) {
    final other = (m['categoryOtherText'] ?? '').toString().trim();
    return other.isEmpty ? path : '$path › $other';
  }
  // بيانات قديمة لسه ما اترحلتش: نجمع الحقول القديمة زي ما هي (من غير شجرة).
  final parts = <String>[
    (m['category'] ?? '').toString(),
    (m['categorySub'] ?? '').toString(),
    (m['categoryOpt'] ?? '').toString(),
    (m['categoryCustom'] ?? '').toString(),
  ].where((e) => e.trim().isNotEmpty).toList();
  return parts.join(' › ');
}
