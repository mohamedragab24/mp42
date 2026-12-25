import 'package:flutter/material.dart';

import '../data/categories_tree.dart';
import '../services/taxonomy_service.dart';
import '../theme/app_theme.dart';

/// W-56: اختيار القسم من الشجرة الموحدة — نفس مصدر الويب والديسكتوب
/// (`taxonomyBundle()` من رد الـfeed، و`/api/taxonomy` كبديل).
///
/// اللي بيتحفظ بقى **معرّفات السيرفر** (`academic`, `academic-university`, …)
/// مش الأسماء العربية، لأن السيرفر بیتحقق إن `categorySub` من الشجرة وبيرجع
/// `invalid-argument` لو جاله معرّف مش منها.
///
/// الملف المحلي `categories_tree.dart` بقى fallback للأوفلاين بس: لو مفيش نت
/// ومفيش كاش، بنعرض الشجرة المحلية (وقتها المعرّف = الاسم زي القديم) بدل ما
/// الشاشة تفضل فاضية.
class CategoryPicker extends StatefulWidget {
  final CategoryChoice value;
  final ValueChanged<CategoryChoice> onChanged;
  final bool required;
  const CategoryPicker({super.key, required this.value, required this.onChanged, this.required = true});

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  late final TextEditingController _custom = TextEditingController(text: widget.value.custom);

  /// الشجرة من السيرفر (أو الكاش). null = لسه بنحمّل.
  Taxonomy? _taxonomy;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadTaxonomy();
  }

  @override
  void didUpdateWidget(covariant CategoryPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value.custom != oldWidget.value.custom && widget.value.custom != _custom.text) {
      _custom.text = widget.value.custom;
    }
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _loadTaxonomy() async {
    Taxonomy t = Taxonomy.empty;
    try {
      t = await TaxonomyService.instance.load();
    } catch (_) {
      t = Taxonomy.empty;
    }
    if (!mounted) return;
    setState(() {
      _taxonomy = t.isEmpty ? null : t;
      _loaded = true;
    });
  }

  CategoryChoice get _v => widget.value;

  bool get _usingServerTree => _taxonomy != null;

  List<TaxonomyNode> get _roots => _taxonomy?.roots ?? const <TaxonomyNode>[];

  List<TaxonomyNode> _childrenOf(String rootId) => _taxonomy?.childrenOf(rootId) ?? const <TaxonomyNode>[];

  /// العنصر الأعمق المختار (المعرّف).
  String get _deepest => _v.opt.isNotEmpty ? _v.opt : (_v.sub.isNotEmpty ? _v.sub : _v.main);

  /// هل محتاجين خانة الكتابة الحرة؟ (ورقة «غير ذلك» في الشجرة الموحدة، أو
  /// العقد المحلية اللي معلّمة `other` في وضع الأوفلاين).
  bool get _needsCustom {
    final deep = _deepest;
    if (deep.isEmpty) return false;
    if (_usingServerTree) return deep == 'other' || deep.endsWith('-other');
    return isOtherNode(_v.main, _v.sub, _v.opt);
  }

  void _emit({String? main, String? mainLabel, String? sub, String? subLabel, String? custom}) {
    final m = main ?? _v.main;
    final mL = main != null ? (mainLabel ?? '') : _v.mainLabel;
    // تغيير مستوى أعلى يصفّر ما تحته.
    final s = main != null ? '' : (sub ?? _v.sub);
    final sL = main != null ? '' : (sub != null ? (subLabel ?? '') : _v.subLabel);
    var c = custom ?? _v.custom;
    if (main != null || sub != null) {
      c = '';
      _custom.clear();
    }
    widget.onChanged(CategoryChoice(main: m, mainLabel: mL, sub: s, subLabel: sL, custom: c));
  }

  Widget _dd({
    required String label,
    required String selectedId,
    required List<({String id, String label})> items,
    required void Function(String id, String label) onPick,
  }) {
    final hasValue = items.any((e) => e.id == selectedId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        // لو القيمة القديمة مش في الشجرة (بيانات قديمة بأسماء عربية) بنعرضها زي ما هي.
        value: hasValue ? selectedId : (selectedId.isEmpty ? null : selectedId),
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final e in items) DropdownMenuItem(value: e.id, child: Text(e.label)),
          if (selectedId.isNotEmpty && !hasValue) DropdownMenuItem(value: selectedId, child: Text(selectedId)),
        ],
        onChanged: (v) {
          if (v == null) return;
          final hit = items.where((e) => e.id == v);
          onPick(v, hit.isEmpty ? v : hit.first.label);
        },
      ),
    );
  }

  /// وضع الأوفلاين: الشجرة المحلية (المعرّف = الاسم).
  Widget _localFallback() {
    final subs = _v.main.isEmpty ? const <CatNode>[] : subsOf(_v.main);
    final opts = _v.sub.isEmpty ? const <CatNode>[] : optsOf(_v.main, _v.sub);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _dd(
        label: 'القسم',
        selectedId: _v.main,
        items: [for (final c in kCategoryTree) (id: c.name, label: c.name)],
        onPick: (id, label) => _emit(main: id, mainLabel: label),
      ),
      if (subs.isNotEmpty)
        _dd(
          label: 'القسم الفرعي',
          selectedId: _v.sub,
          items: [for (final c in subs) (id: c.name, label: c.name)],
          onPick: (id, label) => _emit(sub: id, subLabel: label),
        ),
      if (opts.isNotEmpty)
        _dd(
          label: 'التخصص',
          selectedId: _v.opt,
          items: [for (final c in opts) (id: c.name, label: c.name)],
          onPick: (id, label) => _emit(sub: id, subLabel: label),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }

    if (!_usingServerTree) {
      // مفيش نت ومفيش كاش — الشجرة المحلية أحسن من شاشة فاضية.
      return _withCustomField(_localFallback());
    }

    final subs = _v.main.isEmpty ? const <TaxonomyNode>[] : _childrenOf(_v.main);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _dd(
        label: 'القسم',
        selectedId: _v.main,
        items: [for (final r in _roots) (id: r.id, label: r.label)],
        onPick: (id, label) => _emit(main: id, mainLabel: label),
      ),
      if (subs.isNotEmpty)
        _dd(
          label: 'القسم الفرعي',
          selectedId: _v.sub,
          items: [for (final c in subs) (id: c.id, label: c.label)],
          onPick: (id, label) => _emit(sub: id, subLabel: label),
        ),
    ]);
    return _withCustomField(body);
  }

  Widget _withCustomField(Widget body) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      body,
      if (_needsCustom)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _custom,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'اكتب القسم', hintText: 'اكتب اسم القسم المناسب'),
            onChanged: (t) => _emit(custom: t.trim()),
          ),
        ),
    ]);
  }
}

/// زر فلترة بالأقسام: يفتح نافذة اختيار ويرجّع [CategoryChoice] (فارغ = الكل).
class CategoryFilterButton extends StatelessWidget {
  final CategoryChoice value;
  final ValueChanged<CategoryChoice> onChanged;
  const CategoryFilterButton({super.key, required this.value, required this.onChanged});

  Future<void> _open(BuildContext context) async {
    var temp = value;
    final res = await showModalBottomSheet<CategoryChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setS) => Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('تصفية حسب القسم', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 14),
                CategoryPicker(value: temp, required: false, onChanged: (c) => setS(() => temp = c)),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx, const CategoryChoice()), child: const Text('إظهار الكل'))),
                  const SizedBox(width: 10),
                  Expanded(child: ElevatedButton(onPressed: () => Navigator.pop(ctx, temp), child: const Text('تطبيق'))),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
    if (res != null) onChanged(res);
  }

  @override
  Widget build(BuildContext context) {
    final active = !value.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _open(context),
            icon: Icon(Icons.filter_list, color: active ? AppColors.accent : AppColors.primaryDark),
            label: Text(active ? prettyCategory(value) : 'كل الأقسام', maxLines: 1, overflow: TextOverflow.ellipsis),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), alignment: AlignmentDirectional.centerStart),
          ),
        ),
        if (active) IconButton(onPressed: () => onChanged(const CategoryChoice()), icon: const Icon(Icons.close)),
      ]),
    );
  }
}
