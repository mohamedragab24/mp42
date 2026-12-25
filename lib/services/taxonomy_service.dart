import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/categories_tree.dart';

/// W-56: شجرة التصنيفات الموحدة — مصدر واحد للتطبيق والويب والديسكتوب.
///
/// السيرفر: `GET /api/taxonomy` → `{version, updatedAt, tree:[{id, label,
/// children:[{id,label}]}]}`. بنعمل كاش ٥ دقايق في الذاكرة + نسخة محفوظة في
/// SharedPreferences عشان الفلترة تشتغل حتى من غير نت.
class TaxonomyNode {
  const TaxonomyNode({required this.id, required this.label, this.children = const []});

  final String id;
  final String label;
  final List<TaxonomyNode> children;

  static TaxonomyNode? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? raw['key'] ?? '').toString().trim();
    final label = (raw['label'] ?? raw['name'] ?? raw['title'] ?? id).toString().trim();
    if (id.isEmpty) return null;
    final kids = <TaxonomyNode>[];
    final rawKids = raw['children'];
    if (rawKids is List) {
      for (final k in rawKids) {
        final n = TaxonomyNode.fromJson(k);
        if (n != null) kids.add(n);
      }
    }
    return TaxonomyNode(id: id, label: label.isEmpty ? id : label, children: kids);
  }
}

class Taxonomy {
  const Taxonomy({required this.version, required this.roots});

  final int version;
  final List<TaxonomyNode> roots;

  static const Taxonomy empty = Taxonomy(version: 0, roots: <TaxonomyNode>[]);

  bool get isEmpty => roots.isEmpty;

  /// الفروع اللي تحت جذر معيّن.
  List<TaxonomyNode> childrenOf(String rootId) {
    for (final r in roots) {
      if (r.id == rootId) return r.children;
    }
    return const <TaxonomyNode>[];
  }

  /// الجذر اللي بيحتوي على تصنيف فرعي (أو null).
  String? rootOf(String subId) {
    if (subId.isEmpty) return null;
    for (final r in roots) {
      if (r.id == subId) return r.id;
      for (final c in r.children) {
        if (c.id == subId) return r.id;
      }
    }
    return null;
  }

  String labelOf(String id) {
    for (final r in roots) {
      if (r.id == id) return r.label;
      for (final c in r.children) {
        if (c.id == id) return c.label;
      }
    }
    return id;
  }

  static Taxonomy fromJson(Map<String, dynamic> m) {
    final rawTree = m['tree'] ?? m['roots'] ?? m['categories'];
    final roots = <TaxonomyNode>[];
    if (rawTree is List) {
      for (final n in rawTree) {
        final node = TaxonomyNode.fromJson(n);
        if (node != null) roots.add(node);
      }
    }
    final v = m['version'];
    final version = v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    return Taxonomy(version: version, roots: roots);
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'tree': [
          for (final r in roots)
            {
              'id': r.id,
              'label': r.label,
              'children': [
                for (final c in r.children) {'id': c.id, 'label': c.label},
              ],
            },
        ],
      };
}

class TaxonomyService {
  TaxonomyService._();
  static final TaxonomyService instance = TaxonomyService._();

  static const String url = 'https://www.fahemt.online/api/taxonomy';
  static const String _prefsKey = 'taxonomy_cache_v1';
  static const String _fetchedKey = 'taxonomy_cache_at_ms';
  static const Duration ttl = Duration(minutes: 5);

  Taxonomy? _memory;
  DateTime? _memoryAt;

  /// بترجّع الشجرة: من الذاكرة، ثم من الكاش المحفوظ، ثم من الشبكة.
  /// [force] بتتخطى الكاش (سحب للتحديث).
  Future<Taxonomy> load({bool force = false}) async {
    final t = await _load(force: force);
    // الشاشات بتعرض أسماء الأقسام بشكل متزامن من غير ما تستنى الشبكة.
    TaxonomyLabels.remember(t);
    return t;
  }

  Future<Taxonomy> _load({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _memory != null && _memoryAt != null && now.difference(_memoryAt!) < ttl) {
      return _memory!;
    }
    final cached = await _readCache();
    if (!force && cached != null) {
      _memory = cached;
      _memoryAt = now;
      // تحديث في الخلفية من غير ما نستنى الشبكة.
      _fetch().then((fresh) {
        if (fresh != null && !fresh.isEmpty) {
          _memory = fresh;
          _memoryAt = DateTime.now();
        }
      }).catchError((_) {});
      return cached;
    }
    final fresh = await _fetch();
    if (fresh != null && !fresh.isEmpty) return fresh;
    return cached ?? Taxonomy.empty;
  }

  Future<Taxonomy?> _fetch() async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return null;
      final t = Taxonomy.fromJson(Map<String, dynamic>.from(decoded));
      if (t.isEmpty) return null;
      _memory = t;
      _memoryAt = DateTime.now();
      await _writeCache(t);
      return t;
    } catch (_) {
      return null;
    }
  }

  Future<Taxonomy?> _readCache() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final t = Taxonomy.fromJson(Map<String, dynamic>.from(decoded));
      return t.isEmpty ? null : t;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(Taxonomy t) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsKey, jsonEncode(t.toJson()));
      await sp.setInt(_fetchedKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }
}

/// W-56: آخر شجرة اتقرأت — عشان الشاشات تعرض الأسماء العربية للمعرّفات
/// بشكل متزامن (العناصر في القوايم بتيجي من السيرفر بمعرّفات بس).
class TaxonomyLabels {
  TaxonomyLabels._();

  static Taxonomy? _t;

  static void remember(Taxonomy? t) {
    if (t != null && !t.isEmpty) _t = t;
  }

  static String of(String id) {
    if (id.isEmpty) return '';
    return _t?.labelOf(id) ?? id;
  }
}

/// نص عرض لاختيار قسم: أسماء عربية بدل المعرّفات (`academic › academic-university`).
String prettyCategory(CategoryChoice c) {
  if (c.main.isEmpty) return '';
  final parts = <String>[
    c.mainLabel.isNotEmpty ? c.mainLabel : TaxonomyLabels.of(c.main),
    if (c.sub.isNotEmpty) (c.subLabel.isNotEmpty ? c.subLabel : TaxonomyLabels.of(c.sub)),
    if (c.opt.isNotEmpty) (c.optLabel.isNotEmpty ? c.optLabel : TaxonomyLabels.of(c.opt)),
    if (c.custom.isNotEmpty) c.custom,
  ];
  return parts.where((e) => e.isNotEmpty).join(' › ');
}

/// أدق اسم للقسم (لعنصر بيتعرض في قائمة).
String prettyCategoryLeaf(CategoryChoice c) {
  if (c.custom.isNotEmpty) return c.custom;
  if (c.opt.isNotEmpty) return c.optLabel.isNotEmpty ? c.optLabel : TaxonomyLabels.of(c.opt);
  if (c.sub.isNotEmpty) return c.subLabel.isNotEmpty ? c.subLabel : TaxonomyLabels.of(c.sub);
  return c.mainLabel.isNotEmpty ? c.mainLabel : TaxonomyLabels.of(c.main);
}
