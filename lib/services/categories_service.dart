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
    final g = groupById(groupId);
    if (g == null) return null;
    for (final o in g.options) {
      if (o.id == optionId) return o;
    }
    return null;
  }

  /// مسار العرض الكامل للاختيار (اللي بيتحفظ في `categoryPath`).
  String pathOf(String groupId, String optionId) => option(groupId, optionId)?.path ?? '';
}

/// كاش واحد في الذاكرة لكل التطبيق، وطلب واحد في المرة حتى لو أكتر من شاشة
/// طلبت في نفس اللحظة.
class CategoriesService {
  CategoriesService._();
  static final CategoriesService instance = CategoriesService._();

  CategoriesCatalog _cache = const CategoriesCatalog();
  Future<CategoriesCatalog>? _inflight;

  CategoriesCatalog get cached => _cache;

  Future<CategoriesCatalog> load({bool force = false}) async {
    if (!force && !_cache.isEmpty) return _cache;
    final running = _inflight;
    if (running != null) return running;
    final f = _fetch();
    _inflight = f;
    try {
      final c = await f;
      if (!c.isEmpty) _cache = c;
      return _cache;
    } finally {
      _inflight = null;
    }
  }

  Future<CategoriesCatalog> _fetch() async {
    final raw = await DesktopActionsService.instance.call('getCategories');
    return CategoriesCatalog.fromMap(raw);
  }

  void clear() => _cache = const CategoriesCatalog();
}
