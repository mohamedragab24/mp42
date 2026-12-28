import 'package:flutter/material.dart';

import '../services/taxonomy_service.dart';
import '../theme/app_theme.dart';

/// W-56/W-57: فلتر التصنيفات الموحد — نفس الشجرة اللي على الويب والديسكتوب.
///
/// صف جذور (أكاديمي / مهارات / غير ذلك) وتحته فروع الجذر المختار، وقيمة واحدة
/// بترجع: `categorySub` (أو '' يعني «الكل»). الشكل مقصود يكون صغير ويلف في
/// شريط واحد عشان يتركب في الكورسات والمجموعات والاستفهامات وأعمال المفهمين.
class TaxonomyFilterBar extends StatefulWidget {
  const TaxonomyFilterBar({
    super.key,
    required this.taxonomy,
    required this.selected,
    required this.onChanged,
    this.allLabel = 'الكل',
    this.counts = const {},
    this.showCounts = true,
  });

  final Taxonomy taxonomy;

  /// التصنيف الفرعي المختار، أو '' للكل.
  final String selected;
  final ValueChanged<String> onChanged;
  final String allLabel;

  /// أعداد العناصر لكل معرّف في الشجرة (من `section:'categories'`).
  /// لو الرد قال إنها مقتطعة، فهي حد أدنى — بنعرضها زي ما هي من غير وعود بدقة.
  final Map<String, int> counts;

  /// الشاشات اللي عناصرها مش داخلة في `counts` (زي الاستفهامات) بتقفلها
  /// عشان ما نعرضش أرقام مش دقيقة.
  final bool showCounts;

  String _label(TaxonomyNode n) {
    if (!showCounts) return n.label;
    final c = counts[n.id];
    return c == null ? n.label : '${n.label} ($c)';
  }

  @override
  State<TaxonomyFilterBar> createState() => _TaxonomyFilterBarState();
}

class _TaxonomyFilterBarState extends State<TaxonomyFilterBar> {
  /// الجذر المفتوح دلوقتي (بيتحدد تلقائيًا من الاختيار الحالي).
  String _openRoot = '';

  @override
  void initState() {
    super.initState();
    _openRoot = widget.taxonomy.rootOf(widget.selected) ?? '';
  }

  @override
  void didUpdateWidget(covariant TaxonomyFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      final r = widget.taxonomy.rootOf(widget.selected);
      if (r != null && r != _openRoot) setState(() => _openRoot = r);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.taxonomy;
    if (t.isEmpty) return const SizedBox.shrink();
    final subs = _openRoot.isEmpty ? const <TaxonomyNode>[] : t.childrenOf(_openRoot);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  key: const ValueKey('taxonomy-all'),
                  label: Text(widget.allLabel),
                  selected: widget.selected.isEmpty,
                  onSelected: (_) {
                    setState(() => _openRoot = '');
                    widget.onChanged('');
                  },
                ),
              ),
              for (final r in t.roots)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    key: ValueKey('taxonomy-root-${r.id}'),
                    label: Text(widget._label(r)),
                    selected: _openRoot == r.id,
                    onSelected: (_) {
                      // الضغط على الجذر بيفتح فروعه، والضغط تاني بيقفل ويرجّع الكل.
                      final next = _openRoot == r.id ? '' : r.id;
                      setState(() => _openRoot = next);
                      if (next.isEmpty) widget.onChanged('');
                    },
                  ),
                ),
            ],
          ),
        ),
        if (subs.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final c in subs)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      key: ValueKey('taxonomy-sub-${c.id}'),
                      label: Text(widget._label(c), style: const TextStyle(fontSize: 12.5)),
                      selected: widget.selected == c.id,
                      onSelected: (_) {
                        widget.onChanged(widget.selected == c.id ? '' : c.id);
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (widget.selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
            child: Row(children: [
              const Icon(Icons.filter_alt_outlined, size: 14, color: AppColors.muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'مفلتر بـ${t.labelOf(widget.selected)}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _openRoot = '');
                  widget.onChanged('');
                },
                child: const Text('مسح', style: TextStyle(fontSize: 11.5)),
              ),
            ]),
          ),
      ],
    );
  }
}

/// يبني الشريط من الخدمة (مع تحميل + إعادة محاولة) عشان الشاشات تستخدمه بسطر واحد.
class TaxonomyFilterLoader extends StatefulWidget {
  const TaxonomyFilterLoader({super.key, required this.selected, required this.onChanged});

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  State<TaxonomyFilterLoader> createState() => _TaxonomyFilterLoaderState();
}

class _TaxonomyFilterLoaderState extends State<TaxonomyFilterLoader> {
  Taxonomy _taxonomy = Taxonomy.empty;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await TaxonomyService.instance.load();
    if (!mounted) return;
    setState(() {
      _taxonomy = t;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox(height: 44);
    if (_taxonomy.isEmpty) return const SizedBox.shrink();
    return TaxonomyFilterBar(
      taxonomy: _taxonomy,
      selected: widget.selected,
      onChanged: widget.onChanged,
    );
  }
}
