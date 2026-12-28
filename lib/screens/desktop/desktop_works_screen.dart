import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// W-33: معرض كل أعمال المفهمين على ويندوز.
///
/// مصدر البيانات: desktopMufhem لكل مفهم (لو دالة desktopWorks اتضافت على
/// السيرفر بقت المصدر الأول). فيه فلتر (الكل/فيديو/صور) وبحث بالاسم وترتيب
/// بالأحدث.
class DesktopWorksScreen extends StatefulWidget {
  const DesktopWorksScreen({super.key});

  @override
  State<DesktopWorksScreen> createState() => _DesktopWorksScreenState();
}

class _DesktopWorksScreenState extends State<DesktopWorksScreen> {
  final _api = DesktopApiService();
  final _search = TextEditingController();

  List<Map<String, dynamic>> _works = const [];
  bool _loading = true;
  String? _error;
  String _filter = 'all'; // all | video | image
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = <Map<String, dynamic>>[];
      // desktopWorks لو موجودة (مش في العقد الحالي)، وإلا بنجمع من المفهمين.
      try {
        final direct = await _api.call('desktopWorks', const {});
        final raw = direct['works'];
        if (raw is List && raw.isNotEmpty) {
          all.addAll(raw.whereType<Map>().map((e) => e.cast<String, dynamic>()));
        }
      } catch (_) {}
      if (all.isEmpty) {
        final profiles = await _api.publicProfiles();
        final list = (profiles['profiles'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        for (final p in list.take(12)) {
          final id = (p['uid'] ?? p['id'] ?? '').toString();
          if (id.isEmpty) continue;
          try {
            final d = await _api.mufhemProfile(id);
            final works = (d['works'] as List? ?? const []).whereType<Map>();
            for (final w in works) {
              final m = w.cast<String, dynamic>();
              m['mufhemName'] ??= (p['fullName'] ?? p['name'] ?? '').toString();
              m['mufhemId'] ??= id;
              all.add(m);
            }
          } catch (_) {}
        }
      }
      all.sort((a, b) {
        final ta = (a['createdAt'] ?? '').toString();
        final tb = (b['createdAt'] ?? '').toString();
        return tb.compareTo(ta);
      });
      if (!mounted) return;
      setState(() {
        _works = all;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الأعمال: $e';
      });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final q = _query.trim();
    return _works.where((w) {
      final type = (w['mediaType'] ?? 'video').toString();
      if (_filter == 'video' && type != 'video') return false;
      if (_filter == 'image' && type == 'video') return false;
      if (q.isNotEmpty) {
        final hay = '${w['title'] ?? ''} ${w['mufhemName'] ?? ''} ${w['category'] ?? ''}'.toLowerCase();
        if (!hay.contains(q.toLowerCase())) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('أعمال المفهمين'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: DesktopPage(
        child: Builder(builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            );
          }
          final items = _visible;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'ابحث باسم العمل أو المفهم',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('الكل')),
                  ButtonSegment(value: 'video', label: Text('فيديو')),
                  ButtonSegment(value: 'image', label: Text('صور')),
                ],
                selected: {_filter},
                onSelectionChanged: (v) => setState(() => _filter = v.first),
              ),
            ]),
            const SizedBox(height: 14),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('مفيش أعمال مطابقة.', style: TextStyle(color: AppColors.muted)),
              )
            else
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 300,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) {
                    final w = items[i];
                    final type = (w['mediaType'] ?? 'video').toString();
                    final thumb = (w['thumbnailUrl'] ?? '').toString();
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push('/desktop-work/${w['id']}'),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(
                            child: thumb.isEmpty
                                ? Container(
                                    color: AppColors.paperDim,
                                    child: Icon(
                                      type == 'video' ? Icons.play_circle_outline : Icons.image_outlined,
                                      size: 40,
                                      color: AppColors.primaryDark,
                                    ),
                                  )
                                : Image.network(thumb, fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                          color: AppColors.paperDim,
                                          child: const Icon(Icons.broken_image_outlined),
                                        )),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text((w['title'] ?? '').toString(),
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                              Text((w['mufhemName'] ?? '').toString(),
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                            ]),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
              ),
          ]);
        }),
      ),
    );
  }
}
