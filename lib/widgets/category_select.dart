import 'package:flutter/material.dart';

// التصدير مقصود: كل الشاشات بتستخدم CategorySelection وبتستورد الودجت ده بس.
export '../services/categories_service.dart';
import '../services/categories_service.dart';
import '../theme/app_theme.dart';

/// اختيار تصنيف واحد (select) بمجموعات — التصنيفات من `getCategories` بس.
///
/// كل مجموعة بتظهر كعنوان (optgroup) والعناصر تحته بنص `path` الكامل،
/// ولو العنصر `freeText: true` بيظهر مربع كتابة حر لازم يتملى.
class CategorySelect extends StatefulWidget {
  const CategorySelect({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'التصنيف',
    this.required = true,
    this.allowClear = false,
  });

  final CategorySelection value;
  final ValueChanged<CategorySelection> onChanged;
  final String label;
  final bool required;
  final bool allowClear;

  @override
  State<CategorySelect> createState() => _CategorySelectState();
}

class _CategorySelectState extends State<CategorySelect> {
  CategoriesCatalog? _bundle;
  bool _loading = true;
  bool _failed = false;
  late final TextEditingController _other = TextEditingController(text: widget.value.otherText);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CategorySelect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value.otherText != _other.text && widget.value.otherText != oldWidget.value.otherText) {
      _other.text = widget.value.otherText;
    }
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final b = await CategoriesService.instance.load(force: force);
    if (!mounted) return;
    setState(() {
      _bundle = b;
      _loading = false;
      _failed = b.isEmpty;
    });
  }

  CategoryOption? get _selected => _bundle?.optionById(widget.value.optionId);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 10), Text('بيحمّل التصنيفات…')]),
      );
    }
    if (_failed || _bundle == null || _bundle!.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('تعذر تحميل التصنيفات من السيرفر.', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700, fontSize: 12.5)),
          TextButton(onPressed: () => _load(force: true), child: const Text('إعادة المحاولة')),
        ],
      );
    }
    final groups = _bundle!.groups;
    final items = <DropdownMenuItem<String>>[];
    for (final g in groups) {
      // عنوان المجموعة (optgroup) — مش قابل للاختيار.
      items.add(DropdownMenuItem<String>(
        value: 'g:${g.id}',
        enabled: false,
        child: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: AppColors.muted)),
      ));
      for (final o in g.options) {
        items.add(DropdownMenuItem<String>(value: 'o:${o.id}', child: Text(o.path, overflow: TextOverflow.ellipsis)));
      }
    }
    final current = widget.value.optionId.isEmpty ? null : 'o:${widget.value.optionId}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          value: current,
          isExpanded: true,
          decoration: InputDecoration(labelText: widget.label),
          items: items,
          onChanged: (v) {
            if (v == null || v.startsWith('g:')) return;
            final id = v.substring(2);
            final groupId = _bundle!.groupIdOfOption(id) ?? '';
            final opt = _bundle!.optionById(id);
            if (opt == null) return;
            _other.text = '';
            widget.onChanged(widget.value.withOption(groupId: groupId, option: opt));
          },
        ),
        if (widget.allowClear && widget.value.optionId.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () {
                _other.text = '';
                widget.onChanged(const CategorySelection());
              },
              child: const Text('مسح التصنيف'),
            ),
          ),
        if (_selected?.freeText == true) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _other,
            decoration: InputDecoration(
              labelText: 'اكتب تصنيفك (مطلوب)',
              helperText: _selected!.path,
            ),
            onChanged: (t) => widget.onChanged(widget.value.copyWith(otherText: t)),
          ),
        ],
      ],
    );
  }
}

/// زر تصفية بالتصنيف الجديد: بيفتح شيت فيه `CategorySelect` واحد،
/// والفلترة بترجع بالمعرّفات (`categoryGroupId` / `categoryOptionId`).
class CategoryFilterButton extends StatelessWidget {
  const CategoryFilterButton({super.key, required this.value, required this.onChanged});

  final CategorySelection value;
  final ValueChanged<CategorySelection> onChanged;

  Future<void> _open(BuildContext context) async {
    var temp = value;
    final res = await showModalBottomSheet<CategorySelection>(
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
                const Text('تصفية حسب التصنيف', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 14),
                CategorySelect(value: temp, required: false, onChanged: (c) => setS(() => temp = c)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx, const CategorySelection()), child: const Text('إظهار الكل'))),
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
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: () => _open(context),
          icon: Icon(active ? Icons.filter_alt : Icons.filter_alt_outlined, size: 18),
          label: Text(active ? value.path : 'تصفية حسب التصنيف', overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
