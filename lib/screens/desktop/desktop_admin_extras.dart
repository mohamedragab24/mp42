import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

/// W-48: نواقص لوحة الأدمن على ويندوز — تسجيلات المحاضرات وشكاوى الجلسات.
///
/// **بند سيرفر:** القراءة محتاجة دالة `desktopAdminRecordings` (كل التسجيلات) و
/// `desktopAdminComplaints` (اللي عليها شكوى). الحذف والحل بيستخدموا الدوال
/// الموجودة بالفعل: `adminDeleteLectureRecording {id}` و
/// `adminResolveSessionComplaint {requestId}`.
class DesktopAdminRecordingsScreen extends StatefulWidget {
  const DesktopAdminRecordingsScreen({super.key});

  @override
  State<DesktopAdminRecordingsScreen> createState() => _DesktopAdminRecordingsScreenState();
}

class _DesktopAdminRecordingsScreenState extends State<DesktopAdminRecordingsScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DesktopActionsService.instance.call('desktopAdminRecordings', const {});
      final list = (r['items'] ?? r['recordings'] ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل التسجيلات: ${_msg(e)}';
      });
    }
  }

  Future<void> _delete(Map<String, dynamic> rec) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف التسجيل'),
        content: const Text('هيتشال التسجيل من التخزين نهائيًا. متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DesktopActionsService.instance.call('adminDeleteLectureRecording', {'id': (rec['id'] ?? '').toString()});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتمسح التسجيل.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحذف: ${_msg(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيلات المحاضرات'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('مفيش تسجيلات.', style: TextStyle(color: AppColors.muted)));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final r = _items[i];
            return Card(
              key: ValueKey('admin-recording-${r['id']}'),
              child: ListTile(
                leading: const Icon(Icons.video_library_outlined, color: AppColors.primaryDark),
                title: Text((r['title'] ?? r['groupName'] ?? 'تسجيل').toString()),
                subtitle: Text([
                  if ((r['ownerName'] ?? '').toString().isNotEmpty) (r['ownerName']).toString(),
                  if ((r['durationLabel'] ?? '').toString().isNotEmpty) (r['durationLabel']).toString(),
                  if (r['hasComplaint'] == true) 'عليها شكوى',
                ].join(' · ')),
                trailing: IconButton(
                  tooltip: 'حذف',
                  onPressed: () => _delete(r),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            );
          },
        );
      }),
    );
  }
}

/// شكاوى الجلسات: «تم الحل» بينادي adminResolveSessionComplaint.
class DesktopAdminComplaintsScreen extends StatefulWidget {
  const DesktopAdminComplaintsScreen({super.key});

  @override
  State<DesktopAdminComplaintsScreen> createState() => _DesktopAdminComplaintsScreenState();
}

class _DesktopAdminComplaintsScreenState extends State<DesktopAdminComplaintsScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DesktopActionsService.instance.call('desktopAdminComplaints', const {});
      final list = (r['items'] ?? r['complaints'] ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل الشكاوى: ${_msg(e)}';
      });
    }
  }

  Future<void> _resolve(Map<String, dynamic> c) async {
    final ctrl = TextEditingController();
    final resolution = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حل الشكوى'),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ملخص الحل (يظهر في اللوج)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('تم الحل')),
        ],
      ),
    );
    ctrl.dispose();
    if (resolution == null) return;
    try {
      await DesktopActionsService.instance.call('adminResolveSessionComplaint', {
        'requestId': (c['id'] ?? c['requestId'] ?? '').toString(),
        if (resolution.isNotEmpty) 'resolution': resolution,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتحلت الشكوى.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر الحل: ${_msg(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('شكاوى الجلسات'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('مفيش شكاوى مفتوحة.', style: TextStyle(color: AppColors.muted)));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final c = _items[i];
            return Card(
              key: ValueKey('admin-complaint-${c['id']}'),
              child: ListTile(
                leading: const Icon(Icons.report_gmailerrorred_outlined, color: Colors.redAccent),
                title: Text((c['title'] ?? c['reason'] ?? 'شكوى').toString()),
                subtitle: Text((c['complainantName'] ?? c['uid'] ?? '').toString()),
                trailing: FilledButton(
                  key: ValueKey('admin-resolve-${c['id']}'),
                  onPressed: () => _resolve(c),
                  child: const Text('تم الحل'),
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
