// «كورساتي كمُفهم» على ويندوز: ٣ تابات حسب دورة المراجعة
// (منشورة / قيد المراجعة / مسودات) + وقف واستئناف البيع.
//
// الحالة الحاكمة هي reviewStatus (draft | pending | rejected | published | stopped)
// زي ما اتقرر على السيرفر. الحقل القديم status لسه بيرجع في بعض المستندات، فبنقراه
// كـfallback عشان الشاشة متبقاش فاضية لو المستند قديم.
//
// الدوال المستخدمة: getMyTeachingCourses (قائمة كورساتي كمُفهم)،
// stopSelling / resumeSelling ({courseId}) — موجودة على السيرفر ومحتاجة توكن.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

String _reviewStatus(Map<String, dynamic> m) {
  final s = (m['reviewStatus'] ?? m['status'] ?? '').toString().trim();
  if (s.isEmpty) return 'pending';
  return s;
}

String _statusLabel(String s) => switch (s) {
      'published' => 'منشور',
      'pending' => 'قيد المراجعة',
      'draft' => 'مسودة',
      'rejected' => 'مرفوض',
      'stopped' => 'موقوف',
      _ => s,
    };

Color _statusColor(String s) => switch (s) {
      'published' => AppColors.primaryDark,
      'rejected' => Colors.red,
      'stopped' => Colors.orange,
      _ => AppColors.muted,
    };

class DesktopTeachingCoursesScreen extends StatefulWidget {
  const DesktopTeachingCoursesScreen({super.key});

  @override
  State<DesktopTeachingCoursesScreen> createState() => _DesktopTeachingCoursesScreenState();
}

class _DesktopTeachingCoursesScreenState extends State<DesktopTeachingCoursesScreen> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _courses = const [];
  String _busyId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _actions.call('getMyTeachingCourses', const {});
      final raw = r['courses'] ?? r['items'] ?? r['docs'] ?? const [];
      final list = (raw is List ? raw : const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (!mounted) return;
      setState(() {
        _courses = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل كورساتك: $e';
        _loading = false;
      });
    }
  }

  Future<void> _toggleSelling(Map<String, dynamic> course, bool stop) async {
    final id = (course['id'] ?? '').toString();
    if (id.isEmpty || _busyId.isNotEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(stop ? 'وقف بيع الكورس' : 'استئناف بيع الكورس'),
        content: Text(stop
            ? 'الكورس هيتشال من قائمة الكورسات المتاحة للطلاب، والطلاب اللي شاريينه هيقدروا يكملوا عادي.\nتقدر ترجّعه في أي وقت.'
            : 'الكورس هيرجع يظهر للطلاب ويبقى متاح للشراء تاني.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(stop ? 'وقف البيع' : 'استئناف البيع'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busyId = id);
    try {
      await _actions.call(stop ? 'stopSelling' : 'resumeSelling', {'id': id});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(stop ? 'اتوقف بيع الكورس.' : 'رجع الكورس للبيع.')),
      );
      setState(() => _busyId = '');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر تنفيذ الطلب: $e'),
      ));
    }
  }

  /// تعديل بيانات المسودة/المرفوض بـsaveDraft (السيرفر بيرفض التعديل على
  /// المنشور أو الموقوف بـCOURSE_LOCKED).
  Future<void> _edit(Map<String, dynamic> course) async {
    final id = (course['id'] ?? '').toString();
    if (id.isEmpty || _busyId.isNotEmpty) return;
    final titleCtl = TextEditingController(text: (course['title'] ?? '').toString());
    final descCtl = TextEditingController(text: (course['description'] ?? '').toString());
    final priceCtl = TextEditingController(
      text: course['price'] is num ? (course['price'] as num).toStringAsFixed(0) : (course['price'] ?? '').toString(),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل الكورس'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              key: const ValueKey('edit-course-title'),
              controller: titleCtl,
              decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('edit-course-desc'),
              controller: descCtl,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(labelText: 'الوصف', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('edit-course-price'),
              controller: priceCtl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'السعر (ج.م)', border: OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            key: const ValueKey('edit-course-save'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    final title = titleCtl.text.trim();
    final desc = descCtl.text.trim();
    final price = double.tryParse(priceCtl.text.trim());
    titleCtl.dispose();
    descCtl.dispose();
    priceCtl.dispose();
    if (ok != true || !mounted) return;
    if (title.length < 3 || desc.isEmpty || price == null) {
      setState(() => _error = 'العنوان ٣ حروف على الأقل، والوصف والسعر مطلوبين.');
      return;
    }
    setState(() => _busyId = id);
    try {
      await _actions.call('saveDraft', {
        'kind': 'course',
        'id': id,
        'data': {'title': title, 'description': desc, 'price': price},
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتحفظت التعديلات.')));
      setState(() => _busyId = '');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر حفظ التعديلات: $e'),
      ));
    }
  }

  Future<void> _submit(Map<String, dynamic> course) async {
    final id = (course['id'] ?? '').toString();
    if (id.isEmpty || _busyId.isNotEmpty) return;
    setState(() => _busyId = id);
    try {
      await _actions.call('submitForReview', {'kind': 'course', 'id': id});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اترسل الكورس للمراجعة. هيظهر للطلاب بعد الموافقة.')),
      );
      setState(() => _busyId = '');
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الكورس للمراجعة: $e'),
      ));
    }
  }

  List<Map<String, dynamic>> _inTab(String tab) => switch (tab) {
        'published' => _courses.where((c) {
            final s = _reviewStatus(c);
            return s == 'published' || s == 'stopped';
          }).toList(),
        'pending' => _courses.where((c) {
            final s = _reviewStatus(c);
            return s == 'pending' || s == 'rejected';
          }).toList(),
        _ => _courses.where((c) => _reviewStatus(c) == 'draft').toList(),
      };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('كورساتي كمُفهم'),
          centerTitle: true,
          actions: [
            IconButton(
              key: const ValueKey('teaching-courses-new'),
              tooltip: 'رفع كورس جديد',
              onPressed: () async {
                await context.push('/desktop-course-new');
                if (context.mounted) _load();
              },
              icon: const Icon(Icons.add_circle_outline),
            ),
            IconButton(
              key: const ValueKey('teaching-courses-refresh'),
              tooltip: 'تحديث',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(tabs: [
            Tab(text: 'منشورة'),
            Tab(text: 'قيد المراجعة'),
            Tab(text: 'مسودات'),
          ]),
        ),
        body: Builder(
          builder: (context) {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                  ]),
                ),
              );
            }
            return TabBarView(children: [
              _list('published', 'مفيش كورسات منشورة لسه.'),
              _list('pending', 'مفيش كورسات مستنية المراجعة.'),
              _list('draft', 'مفيش مسودات محفوظة.'),
            ]);
          },
        ),
      ),
    );
  }

  Widget _list(String tab, String emptyText) {
    final items = _inTab(tab);
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(emptyText, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final c = items[i];
        final id = (c['id'] ?? '').toString();
        final status = _reviewStatus(c);
        final title = (c['title'] ?? 'بدون عنوان').toString();
        final price = c['price'];
        final subtitleParts = <String>[
          if (price is num) '${price.toStringAsFixed(0)} ج.م',
          if ((c['lessonsCount'] ?? c['lessons']) != null) '${c['lessonsCount'] ?? (c['lessons'] is List ? (c['lessons'] as List).length : '')} درس',
          if ((c['rejectReason'] ?? c['reviewNote'] ?? '').toString().isNotEmpty)
            'سبب الرفض: ${c['rejectReason'] ?? c['reviewNote']}',
        ];
        final canStop = status == 'published';
        final canResume = status == 'stopped';
        return Card(
          key: ValueKey('teaching-course-$id'),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.primaryLight,
              backgroundImage: (c['coverUrl'] ?? c['imageUrl'] ?? '').toString().isNotEmpty
                  ? NetworkImage((c['coverUrl'] ?? c['imageUrl']).toString())
                  : null,
              child: const Icon(Icons.menu_book, color: AppColors.primaryDark),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: _statusColor(status).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(_statusLabel(status),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _statusColor(status))),
                  ),
                  if (subtitleParts.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(subtitleParts.join(' · '),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ]),
              ],
            ),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (status == 'draft' || status == 'rejected')
                TextButton.icon(
                  key: ValueKey('teaching-course-edit-$id'),
                  onPressed: _busyId.isEmpty ? () => _edit(c) : null,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('تعديل'),
                ),
              if (status == 'draft' || status == 'rejected')
                TextButton.icon(
                  key: ValueKey('teaching-course-submit-$id'),
                  onPressed: _busyId.isEmpty ? () => _submit(c) : null,
                  icon: _busyId == id
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_outlined, size: 18),
                  label: const Text('إرسال للمراجعة'),
                ),
              if (canStop || canResume)
                TextButton.icon(
                  key: ValueKey('teaching-course-${canStop ? 'stop' : 'resume'}-$id'),
                  onPressed: _busyId.isEmpty ? () => _toggleSelling(c, canStop) : null,
                  icon: _busyId == id
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(canStop ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 18),
                  label: Text(canStop ? 'وقف البيع' : 'استئناف'),
                ),
              // W-45: ملفات الكورس واختباراته.
              IconButton(
                key: ValueKey('teaching-course-files-$id'),
                tooltip: 'ملفات واختبارات',
                onPressed: id.isEmpty ? null : () => context.push('/desktop-course-admin/$id'),
                icon: const Icon(Icons.folder_open_outlined),
              ),
              IconButton(
                tooltip: 'فتح صفحة الكورس',
                onPressed: id.isEmpty ? null : () => context.push('/desktop-course/$id'),
                icon: const Icon(Icons.chevron_left),
              ),
            ]),
          ),
        );
      },
    );
  }
}
