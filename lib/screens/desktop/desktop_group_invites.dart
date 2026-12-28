// «دعواتي» على ويندوز: الانضمام للمجموعات بالدعوة بس (مفيش طلب انضمام).
//   listMyGroupInvites {} -> {invites:[{id, groupId, groupName, ownerUid, ownerName,
//     toName, status, createdAtMs}]}
//   respondGroupInvite {inviteId, accept} -> {ok, joined, groupId?}
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

class DesktopGroupInvitesScreen extends StatefulWidget {
  const DesktopGroupInvitesScreen({super.key});

  @override
  State<DesktopGroupInvitesScreen> createState() => _DesktopGroupInvitesScreenState();
}

class _DesktopGroupInvitesScreenState extends State<DesktopGroupInvitesScreen> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _invites = const [];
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
      final r = await _actions.call('listMyGroupInvites', const {});
      final raw = r['invites'] ?? const [];
      if (!mounted) return;
      setState(() {
        _invites = (raw is List ? raw : const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الدعوات: $e';
        _loading = false;
      });
    }
  }

  Future<void> _respond(Map<String, dynamic> invite, bool accept) async {
    final id = (invite['id'] ?? '').toString();
    if (id.isEmpty || _busyId.isNotEmpty) return;
    setState(() => _busyId = id);
    try {
      final r = await _actions.call('respondGroupInvite', {'inviteId': id, 'accept': accept});
      if (!mounted) return;
      setState(() => _busyId = '');
      final joined = r['joined'] == true;
      final gid = (r['groupId'] ?? invite['groupId'] ?? '').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(accept ? 'انضميت للمجموعة.' : 'اعتذرت عن الدعوة.')),
      );
      await _load();
      if (joined && gid.isNotEmpty && mounted) {
        await context.push('/desktop-group/$gid');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = '');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر الرد على الدعوة: $e'),
      ));
    }
  }

  String _date(dynamic ms) {
    final v = ms is num ? ms.toInt() : int.tryParse('$ms');
    if (v == null || v <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(v);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final pending = _invites.where((i) => (i['status'] ?? 'pending').toString() == 'pending').toList();
    final done = _invites.where((i) => (i['status'] ?? 'pending').toString() != 'pending').toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('دعواتي'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const ValueKey('group-invites-refresh'),
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Builder(builder: (context) {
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
        if (_invites.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('مفيش دعوات لسه. لما مُفهم يدعوك لمجموعة هتظهر هنا.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            ),
          );
        }
        Widget tile(Map<String, dynamic> i, {required bool actionable}) {
          final id = (i['id'] ?? '').toString();
          final status = (i['status'] ?? 'pending').toString();
          final group = (i['groupName'] ?? 'مجموعة').toString();
          final owner = (i['ownerName'] ?? '').toString();
          return Card(
            key: ValueKey('group-invite-$id'),
            child: ListTile(
              leading: const CircleAvatar(backgroundColor: AppColors.primaryLight, child: Icon(Icons.groups, color: AppColors.primaryDark)),
              title: Text(group, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text([
                if (owner.isNotEmpty) 'من $owner',
                _date(i['createdAtMs']),
                if (!actionable) (status == 'accepted' ? 'مقبولة' : 'مرفوضة'),
              ].where((e) => e.isNotEmpty).join(' · ')),
              trailing: actionable
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                        key: ValueKey('group-invite-decline-$id'),
                        onPressed: _busyId.isEmpty ? () => _respond(i, false) : null,
                        child: const Text('رفض'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        key: ValueKey('group-invite-accept-$id'),
                        onPressed: _busyId.isEmpty ? () => _respond(i, true) : null,
                        child: _busyId == id
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('قبول'),
                      ),
                    ])
                  : null,
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (pending.isNotEmpty) ...[
              const Text('دعوات مستنية ردك', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              ...pending.map((i) => tile(i, actionable: true)),
              const SizedBox(height: 16),
            ],
            if (done.isNotEmpty) ...[
              const Text('دعوات اترد عليها', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              ...done.map((i) => tile(i, actionable: false)),
            ],
          ],
        );
      }),
    );
  }
}
