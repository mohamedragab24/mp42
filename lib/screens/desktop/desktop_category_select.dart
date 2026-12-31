import 'package:flutter/material.dart';

import '../../services/categories_service.dart';
import '../../theme/app_theme.dart';

/// اختيار تصنيف واحد من تصنيفات السيرفر (`getCategories`).
///
/// الشكل المطلوب: select واحد، وكل `group` بيظهر كـoptgroup (عنوان مجموعة
/// مقفول للاختيار) وتحته خياراته، ونص كل خيار هو `path`. لو الخيار
/// `freeText: true` بيظهر مربع كتابة حر ولازم يتملى.
class DesktopCategoryValue {
  final String groupId;
  final String optionId;
  final String path;
  final String otherText;

  const DesktopCategoryValue({
    this.groupId = '',
    this.optionId = '',
    this.path = '',
    this.otherText = '',
  });

  bool get isEmpty => groupId.isEmpty || optionId.isEmpty;

  bool get isComplete => !isEmpty && (otherText.trim().isNotEmpty || path.isNotEmpty);

  DesktopCategoryValue copyWith({String? groupId, String? optionId, String? path, String? otherText}) =>
      DesktopCategoryValue(
        groupId: groupId ?? this.groupId,
        optionId: optionId ?? this.optionId,
        path: path ?? this.path,
        otherText: otherText ?? this.otherText,
      );

  /// الحقول اللي بتتحفظ على العنصر (استفهام/كورس/مجموعة) في السيرفر.
  Map<String, dynamic> toFields() => <String, dynamic>{
        'categoryGroupId': groupId,
        'categoryOptionId': optionId,
        'categoryPath': path,
        'categoryOtherText': otherText.trim(),
        // الحقل النصي القديم بيفضل متزامن عشان أي شاشة قديمة متتكسرش.
        'category': path,
      };
}

/// select تصنيف كامل (بمربع كتابة حر لو الخيار بيطلبه).
class DesktopCategorySelect extends StatefulWidget {
  const DesktopCategorySelect({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'التصنيف',
    this.keyPrefix = 'desktop-category',
  });

  final DesktopCategoryValue value;
  final ValueChanged<DesktopCategoryValue> onChanged;
  final String label;
  final String keyPrefix;

  @override
  State<DesktopCategorySelect> createState() => _DesktopCategorySelectState();
}

class _DesktopCategorySelectState extends State<DesktopCategorySelect> {
  CategoriesCatalog _catalog = const CategoriesCatalog();
  bool _loading = true;
  String? _error;
  late final TextEditingController _other =
      TextEditingController(text: widget.value.otherText);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await CategoriesService.instance.load();
      if (!mounted) return;
      setState(() {
        _catalog = c;
        _loading = false;
        _error = c.isEmpty ? 'تعذّر تحميل التصنيفات. حدّث الصفحة وجرّب تاني.' : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل التصنيفات: $e';
      });
    }
  }

  String get _encoded =>
      widget.value.isEmpty ? '' : '${widget.value.groupId}::${widget.value.optionId}';

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5))),
          TextButton(onPressed: () { setState(() => _loading = true); _load(); }, child: const Text('حاول تاني')),
        ]),
      );
    }
    final selected = _catalog.option(widget.value.groupId, widget.value.optionId);
    final needsText = selected?.freeText == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('${widget.keyPrefix}-select'),
          value: _encoded.isEmpty ? null : _encoded,
          isExpanded: true,
          decoration: InputDecoration(labelText: widget.label, border: const OutlineInputBorder()),
          items: _items(),
          onChanged: (v) {
            if (v == null || v.isEmpty) return;
            final parts = v.split('::');
            final groupId = parts.isNotEmpty ? parts[0] : '';
            final optionId = parts.length > 1 ? parts[1] : '';
            final opt = _catalog.option(groupId, optionId);
            widget.onChanged(DesktopCategoryValue(
              groupId: groupId,
              optionId: optionId,
              path: opt?.path ?? '',
              otherText: opt?.freeText == true ? widget.value.otherText : '',
            ));
          },
        ),
        if (needsText) ...[
          const SizedBox(height: 10),
          TextField(
            key: ValueKey('${widget.keyPrefix}-other'),
            controller: _other,
            decoration: InputDecoration(
              labelText: 'اكتب التصنيف بنفسك *',
              border: const OutlineInputBorder(),
              helperText: 'الخيار «${selected?.label ?? ''}» بيحتاج توضيح',
            ),
            onChanged: (v) => widget.onChanged(widget.value.copyWith(otherText: v)),
          ),
        ],
      ],
    );
  }

  List<DropdownMenuItem<String>> _items() {
    final out = <DropdownMenuItem<String>>[];
    for (final g in _catalog.groups) {
      // عنوان المجموعة (optgroup) — مش قابل للاختيار.
      out.add(DropdownMenuItem<String>(
        key: ValueKey('${widget.keyPrefix}-group-${g.id}'),
        enabled: false,
        value: '__group__${g.id}',
        child: Text(
          g.name,
          style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.primaryDark, fontSize: 12.5),
        ),
      ));
      for (final o in g.options) {
        out.add(DropdownMenuItem<String>(
          key: ValueKey('${widget.keyPrefix}-opt-${g.id}-${o.id}'),
          value: '${g.id}::${o.id}',
          child: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text(o.path, overflow: TextOverflow.ellipsis),
          ),
        ));
      }
    }
    return out;
  }
}

/// شريط فلترة البحث بالتصنيف: «كل التصنيفات» + المجموعات وخياراتها.
///
/// الفلترة بالمعرّفات (`categoryGroupId` / `categoryOptionId`) — مش بالنص.
class DesktopCategoryFilter extends StatefulWidget {
  const DesktopCategoryFilter({
    super.key,
    required this.groupId,
    required this.optionId,
    required this.onChanged,
    this.keyPrefix = 'desktop-category-filter',
  });

  final String groupId;
  final String optionId;
  final void Function(String groupId, String optionId) onChanged;
  final String keyPrefix;

  @override
  State<DesktopCategoryFilter> createState() => _DesktopCategoryFilterState();
}

class _DesktopCategoryFilterState extends State<DesktopCategoryFilter> {
  CategoriesCatalog _catalog = const CategoriesCatalog();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await CategoriesService.instance.load();
      if (!mounted) return;
      setState(() {
        _catalog = c;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _catalog.isEmpty) return const SizedBox.shrink();
    final encoded = widget.optionId.isEmpty ? '' : '${widget.groupId}::${widget.optionId}';
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem<String>(value: '', child: Text('كل التصنيفات')),
    ];
    for (final g in _catalog.groups) {
      items.add(DropdownMenuItem<String>(
        enabled: false,
        value: '__group__${g.id}',
        child: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.primaryDark, fontSize: 12.5)),
      ));
      for (final o in g.options) {
        items.add(DropdownMenuItem<String>(
          value: '${g.id}::${o.id}',
          child: Text(o.path, overflow: TextOverflow.ellipsis),
        ));
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: ValueKey('${widget.keyPrefix}-select'),
          value: encoded,
          isExpanded: true,
          items: items,
          onChanged: (v) {
            if (v == null) return;
            if (v.isEmpty) {
              widget.onChanged('', '');
              return;
            }
            final parts = v.split('::');
            widget.onChanged(parts.isNotEmpty ? parts[0] : '', parts.length > 1 ? parts[1] : '');
          },
        ),
      ),
    );
  }
}
