import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/api_functions.dart';
import '../services/course_groups_service.dart';
import '../theme/app_theme.dart';

/// AND-18: «تفريغ مساحة» — المالك يشوف كل محتوى المجموعة بحجمه ونوعه ويحذف
/// عنصر واحد أو الكل. الأرقام (المستخدم/السعة) من getGroupPlanUsage،
/// والحذف بيمر بالسيرفر (deleteGroupContent) مش بمسح مباشر من العميل.
class GroupSpaceScreen extends StatefulWidget {
  final String groupId;
  const GroupSpaceScreen({super.key, required this.groupId});

  @override
  State<GroupSpaceScreen> createState() => _GroupSpaceScreenState();
}

class _GroupSpaceItem {
  final String kind;
  final String id;
  final String title;
  final int size;
  const GroupSpaceItem({required this.kind, required this.id, required this.title, required this.size});
}

class _GroupSpaceScreenState extends State<GroupSpaceScreen> {
  final List<GroupSpaceItem> _items = [];
  GroupPlanUsage? _usage;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static int _sizeOf(Map<String, dynamic> d) {
    final v = d['size'] ?? d['bytes'] ?? d['sizeBytes'] ?? 0;
    return v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final db = FirebaseFirestore.instance;
    final items = <GroupSpaceItem>[];
    try {
      for (final kind in const ['videos', 'files']) {
        final snap = await db.collection('groups').doc(widget.groupId).collection(kind).get();
        for (final d in snap.docs) {
          final m = d.data();
          items.add(GroupSpaceItem(
            kind: kind,
            id: d.id,
            title: (m['title'] ?? m['name'] ?? d.id).toString(),
            size: _sizeOf(m),
          ));
        }
      }
    } catch (e) {
      _error = 'تعذر تحميل محتوى المجموعة: $e';
    }
    GroupPlanUsage? usage;
    try {
      usage = await CourseGroupsService.instance.planUsage(widget.groupId);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _usage = usage;
      _loading = false;
    });
  }

  String _mb(int bytes) {
    if (bytes <= 0) return '—';
    final mb = bytes / (1024 * 1024);
    return mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} جيجا' : '${mb.toStringAsFixed(1)} ميجا';
  }

  Future<bool> _confirm(String what) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('هيتحذف $what نهائيًا من المجموعة، والمساحة المستخدمة هتتحدّث فورًا.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('احذف')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _delete(GroupSpaceItem item) async {
    if (_busy) return;
    if (!await _confirm('«${item.title}»')) return;
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('deleteGroupContent').call<Map<String, dynamic>>({
        'groupId': widget.groupId,
        'kind': item.kind,
        'id': item.id,
      });
      bumpGroupUsage();
      setState(() => _items.removeWhere((e) => e.kind == item.kind && e.id == item.id));
      try {
        _usage = await CourseGroupsService.instance.planUsage(widget.groupId);
      } catch (_) {}
      if (mounted) setState(() {});
    } on FirebaseFunctionsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'تعذر الحذف')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر الحذف')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAll() async {
    if (_busy || _items.isEmpty) return;
    if (!await _confirm('كل محتوى المجموعة (${_items.length} عنصر)')) return;
    setState(() => _busy = true);
    var failed = 0;
    for (final item in List<GroupSpaceItem>.from(_items)) {
      try {
        await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('deleteGroupContent').call<Map<String, dynamic>>({
          'groupId': widget.groupId,
          'kind': item.kind,
          'id': item.id,
        });
        setState(() => _items.removeWhere((e) => e.kind == item.kind && e.id == item.id));
      } catch (_) {
        failed++;
      }
    }
    bumpGroupUsage();
    try {
      _usage = await CourseGroupsService.instance.planUsage(widget.groupId);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    if (failed > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('مقدرناش نحذف $failed عنصر — جرّب تاني')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final storage = _usage?.storage;
    return Scaffold(
      appBar: AppBar(
        title: const Text('تفريغ مساحة'),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(
        children: [
          if (storage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  'المستخدم ${_mb(storage.used)} من ${storage.limit == null ? 'مساحة غير محدودة' : _mb(storage.limit!)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: storage.percent <= 0 ? 0 : (storage.percent / 100).clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: Colors.white,
                  color: storage.full ? const Color(0xFFB91C1C) : AppColors.accent,
                ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(children: [
              Expanded(
                child: Text('${_items.length} عنصر', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              OutlinedButton.icon(
                onPressed: _busy || _items.isEmpty ? null : _deleteAll,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('حذف الكل'),
              ),
            ]),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C)))),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('مفيش محتوى في المجموعة', textAlign: TextAlign.center)))
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          return Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.accentLight)),
                            child: ListTile(
                              leading: Icon(item.kind == 'videos' ? Icons.play_circle_outline : Icons.picture_as_pdf_outlined),
                              title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text('${item.kind == 'videos' ? 'فيديو' : 'ملف'} • ${_mb(item.size)}'),
                              trailing: IconButton(
                                tooltip: 'حذف',
                                onPressed: _busy ? null : () => _delete(item),
                                icon: const Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
