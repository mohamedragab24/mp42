import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/r2_upload.dart';
import '../../theme/app_theme.dart';

/// W-44: إدارة المجموعة من ويندوز (كانت من الموبايل بس).
/// البيانات + الأعضاء (إزالة/طلبات انضمام/رابط انضمام) + المحتوى + الاختبار.
class DesktopGroupAdminScreen extends StatefulWidget {
  const DesktopGroupAdminScreen({super.key, required this.groupId});

  final String groupId;

  @override
  State<DesktopGroupAdminScreen> createState() => _DesktopGroupAdminScreenState();
}

class _DesktopGroupAdminScreenState extends State<DesktopGroupAdminScreen> with SingleTickerProviderStateMixin {
  final _actions = DesktopActionsService.instance;
  final _api = DesktopApiService();
  late final TabController _tabs = TabController(length: 4, vsync: this);

  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _requests = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _joinUrl = '';

  /// DSK-12: استهلاك مساحة المجموعة (getGroupPlanUsage) لحساب اللي هيتحرر بالحذف.
  Map<String, dynamic> _usage = const <String, dynamic>{};

  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _contentTitle = TextEditingController();
  final _quizTitle = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _loadUsage();
  }

  /// DSK-12: مساحة المجموعة المستخدمة (ميجا/جيجا) من السيرفر.
  Future<void> _loadUsage() async {
    try {
      final u = await _actions.call('getGroupPlanUsage', {'groupId': widget.groupId});
      if (!mounted) return;
      setState(() => _usage = u);
    } catch (_) {}
  }

  double get _usedGb {
    for (final k in const ['usedGb', 'usedGB', 'gb']) {
      final v = _usage[k];
      if (v is num) return v.toDouble();
      if (v is String) {
        final d = double.tryParse(v);
        if (d != null) return d;
      }
    }
    for (final k in const ['usedBytes', 'bytes', 'sizeBytes']) {
      final v = _usage[k];
      if (v is num && v > 0) return v / (1024 * 1024 * 1024);
    }
    for (final k in const ['usedMb', 'usedMB', 'mb']) {
      final v = _usage[k];
      if (v is num && v > 0) return v / 1024;
    }
    return 0;
  }

  /// DSK-12: حذف كل محتوى المجموعة بعد تأكيد صريح، بنصوص SHR-32.
  Future<void> _deleteContent() async {
    if (_busy) return;
    final gb = _usedGb;
    final sizeText = gb > 0 ? '${gb.toStringAsFixed(1)} جيجا' : 'المحتوى';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('desktop-group-delete-content-dialog'),
        title: const Text('حذف محتوى المجموعة'),
        content: Text(
          'سيتم حذف $sizeText من محتوى المجموعة (الفيديوهات والملفات) نهائيًا، '
          'ويتم تحرير المساحة دي من باقة المجموعة. الحذف ما بيرجعش.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          FilledButton(
            key: const ValueKey('desktop-group-delete-content-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حذف المحتوى'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      // عقد السيرفر: deleteGroupContent {groupId, kind, id} → {ok, storageBytes, contentCount}.
      // kind بيشمل recordings. بنجيب محتوى المجموعة وبنحذف عنصر عنصر.
      final data = await _api.groupDetail(widget.groupId);
      final items = <({String kind, String id})>[];
      void collect(String key, String kind) {
        final raw = data[key];
        if (raw is! List) return;
        for (final e in raw) {
          if (e is! Map) continue;
          final id = (e['id'] ?? '').toString();
          if (id.isNotEmpty) items.add((kind: kind, id: id));
        }
      }

      collect('videos', 'video');
      collect('files', 'file');
      collect('recordings', 'recording');
      var freedBytes = 0;
      var removed = 0;
      for (final it in items) {
        final res = await _actions.call('deleteGroupContent', {
          'groupId': widget.groupId,
          'kind': it.kind,
          'id': it.id,
        });
        final bytes = res['storageBytes'];
        if (bytes is num) freedBytes += bytes.toInt();
        final c = res['contentCount'];
        removed += (c is num && c > 0) ? c.toInt() : 1;
      }
      await _loadUsage();
      if (!mounted) return;
      final gb = freedBytes / (1024 * 1024 * 1024);
      _snack(gb > 0
          ? 'اتحذف محتوى المجموعة ($removed عنصر) واتحرر ${gb.toStringAsFixed(1)} جيجا.'
          : 'اتحذف محتوى المجموعة ($removed عنصر).');
      await _load();
    } catch (e) {
      if (mounted) _snack('تعذّر حذف المحتوى: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _contentTitle.dispose();
    _quizTitle.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.groupDetail(widget.groupId);
      List<Map<String, dynamic>> l(String k) =>
          (data[k] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      final g = (data['group'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      List<Map<String, dynamic>> reqs = const [];
      String url = '';
      try {
        final r = await _actions.call('listGroupJoinRequests', {'groupId': widget.groupId});
        reqs = (r['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      } catch (_) {}
      try {
        final j = await _actions.call('getGroupJoinLink', {'groupId': widget.groupId});
        url = (j['url'] ?? '').toString();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _name.text = (g['name'] ?? '').toString();
        _desc.text = (g['description'] ?? g['desc'] ?? '').toString();
        _members = l('members');
        _requests = reqs;
        _joinUrl = url;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _msg(e);
        _loading = false;
      });
    }
  }

  Future<void> _saveInfo() async {
    setState(() => _busy = true);
    try {
      await _actions.call('updateGroupInfo', {
        'groupId': widget.groupId,
        'name': _name.text.trim(),
        'description': _desc.text.trim(),
      });
      _snack('اتحفظت بيانات المجموعة.');
      await _load();
    } catch (e) {
      // دالة تعديل بيانات المجموعة لسه مش على السيرفر — بند سيرفر متبلّغ عنه.
      _snack('تعذّر الحفظ: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeMember(Map<String, dynamic> m) async {
    final uid = (m['uid'] ?? m['id'] ?? '').toString();
    if (uid.isEmpty) return;
    final name = (m['fullName'] ?? m['name'] ?? 'العضو').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إزالة عضو'),
        content: Text('تشيل «$name» من المجموعة؟ مش هيرجع يشوف المحتوى.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إزالة')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _actions.call('removeGroupMember', {'groupId': widget.groupId, 'uid': uid});
      _snack('اتشال من المجموعة.');
      await _load();
    } catch (e) {
      _snack('تعذّرت الإزالة: ${_msg(e)}');
    }
  }

  Future<void> _respond(Map<String, dynamic> r, bool accept) async {
    try {
      await _actions.call('respondJoinRequest', {
        'groupId': widget.groupId,
        'uid': r['uid'],
        'accept': accept,
      });
      setState(() => _requests.removeWhere((x) => x['uid'] == r['uid']));
      _snack(accept ? 'اتقبل الطلب.' : 'اترفض الطلب.');
    } catch (e) {
      _snack(_msg(e));
    }
  }

  Future<void> _uploadContent() async {
    final title = _contentTitle.text.trim();
    if (title.isEmpty) {
      _snack('اكتب عنوان المحتوى الأول.');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['mp4', 'mov', 'pdf']);
    final path = picked?.files.single.path;
    if (path == null) return;
    final file = File(path);
    final name = file.uri.pathSegments.last;
    final lower = name.toLowerCase();
    final isVideo = lower.endsWith('.mp4') || lower.endsWith('.mov');
    final contentType = isVideo ? (lower.endsWith('.mov') ? 'video/quicktime' : 'video/mp4') : 'application/pdf';
    setState(() => _busy = true);
    try {
      final size = await file.length();
      // W-58: السيرفر والموبايل بيستخدموا 'videos' و'files' (جمع) — 'video'/'file'
      // المفرد كان بيرجع خطأ فالرفع ماكانش بيشتغل على ويندوز.
      final kind = isVideo ? 'videos' : 'files';
      final res = await _actions.call('createGroupUploadUrl', {
        'groupId': widget.groupId,
        'kind': kind,
        'fileName': name,
        'contentType': contentType,
        'size': size,
      });
      final url = (res['url'] ?? '').toString();
      final key = (res['key'] ?? '').toString();
      if (url.isEmpty || key.isEmpty) throw Exception('رابط الرفع غير مكتمل من السيرفر');
      await R2Uploader.put(url: url, file: file, contentType: contentType);
      await _actions.call('registerGroupContent', {
        'groupId': widget.groupId,
        'kind': kind,
        'title': title,
        'r2Key': key,
        'size': size,
        'contentType': contentType,
      });
      _contentTitle.clear();
      _snack('اترفع المحتوى.');
    } catch (e) {
      _snack('تعذّر الرفع: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createQuiz() async {
    final title = _quizTitle.text.trim();
    if (title.isEmpty) {
      _snack('اكتب عنوان الاختبار.');
      return;
    }
    final questions = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (_) => const _QuizQuestionsDialog(),
    );
    if (questions == null || questions.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _actions.call('createGroupQuiz', {
        'groupId': widget.groupId,
        'title': title,
        'questions': questions,
      });
      _quizTitle.clear();
      _snack('اتعمل الاختبار.');
    } catch (e) {
      _snack('تعذّر إنشاء الاختبار: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('إدارة المجموعة'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
        bottom: TabBar(controller: _tabs, tabs: const [
          Tab(text: 'البيانات'),
          Tab(text: 'الأعضاء'),
          Tab(text: 'المحتوى'),
          Tab(text: 'اختبار'),
        ]),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ]),
          );
        }
        return TabBarView(controller: _tabs, children: [
          _infoTab(),
          _membersTab(),
          _contentTab(),
          _quizTab(),
        ]);
      }),
    );
  }

  Widget _infoTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم المجموعة')),
        const SizedBox(height: 12),
        TextField(controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-group-save-info'),
            onPressed: _busy ? null : _saveInfo,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ'),
          ),
        ),
      ]),
    );
  }

  Widget _membersTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        if (_joinUrl.isNotEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.link, color: AppColors.primaryDark),
              title: const Text('رابط الانضمام'),
              subtitle: Text(_joinUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: TextButton.icon(
                key: const ValueKey('desktop-group-copy-link'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: _joinUrl));
                  _snack('اتنسخ رابط الانضمام.');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('نسخ'),
              ),
            ),
          ),
        const SizedBox(height: 10),
        if (_requests.isNotEmpty) ...[
          const Text('طلبات الانضمام', style: TextStyle(fontWeight: FontWeight.w800)),
          ..._requests.map((r) => ListTile(
                leading: const Icon(Icons.person_add_outlined),
                title: Text((r['fullName'] ?? r['name'] ?? r['uid'] ?? 'طالب').toString()),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: 'قبول',
                    onPressed: () => _respond(r, true),
                    icon: const Icon(Icons.check_circle_outline, color: Colors.green),
                  ),
                  IconButton(
                    tooltip: 'رفض',
                    onPressed: () => _respond(r, false),
                    icon: const Icon(Icons.cancel_outlined, color: Colors.redAccent),
                  ),
                ]),
              )),
          const Divider(),
        ],
        Text('الأعضاء (${_members.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        ..._members.map((m) {
          final role = (m['role'] ?? m['groupRole'] ?? 'member').toString();
          final isOwner = role == 'owner' || role == 'admin';
          return ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text((m['fullName'] ?? m['name'] ?? m['uid'] ?? '').toString()),
            subtitle: Text(role),
            trailing: isOwner
                ? const Chip(label: Text('مالك/مشرف'))
                : IconButton(
                    key: ValueKey('desktop-group-remove-${m['uid'] ?? m['id']}'),
                    tooltip: 'إزالة',
                    onPressed: () => _removeMember(m),
                    icon: const Icon(Icons.person_remove_outlined),
                  ),
          );
        }),
        if (_members.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('مفيش أعضاء ظاهرين.')),
      ]),
    );
  }

  Widget _contentTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        TextField(controller: _contentTitle, decoration: const InputDecoration(labelText: 'عنوان الفيديو أو الملف')),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-group-upload'),
            onPressed: _busy ? null : _uploadContent,
            icon: const Icon(Icons.upload_file),
            label: const Text('ارفع فيديو أو PDF'),
          ),
        ),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
        const Divider(height: 32),
        // DSK-12: المساحة المستخدمة + حذف المحتوى (نصوص SHR-32).
        Row(children: [
          const Icon(Icons.storage_outlined, size: 20, color: AppColors.primaryDark),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _usedGb > 0 ? 'المساحة المستخدمة: ${_usedGb.toStringAsFixed(1)} جيجا' : 'المساحة المستخدمة: مش معروفة',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        // إضافة مساحة: بندفع من نفس شاشة الدفع (kind: storage_addon).
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-group-storage-addon'),
            onPressed: () => context.push(
              '/desktop-checkout?kind=storage_addon&id=${widget.groupId}'
              '&title=${Uri.encodeQueryComponent('إضافة مساحة للمجموعة')}',
            ),
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('إضافة مساحة'),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey('desktop-group-delete-content'),
            onPressed: _busy ? null : _deleteContent,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('حذف محتوى المجموعة'),
          ),
        ),
      ]),
    );
  }

  Widget _quizTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        TextField(controller: _quizTitle, decoration: const InputDecoration(labelText: 'عنوان الاختبار')),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-group-quiz'),
            onPressed: _busy ? null : _createQuiz,
            icon: const Icon(Icons.quiz_outlined),
            label: const Text('أضف أسئلة وأنشئ الاختبار'),
          ),
        ),
      ]),
    );
  }
}

/// حوار أسئلة الاختبار: سؤال اختيار من متعدد أو مقالي، بدرجة لكل سؤال.
class _QuizQuestionsDialog extends StatefulWidget {
  const _QuizQuestionsDialog();

  @override
  State<_QuizQuestionsDialog> createState() => _QuizQuestionsDialogState();
}

class _Q {
  final text = TextEditingController();
  final options = List.generate(4, (_) => TextEditingController());
  final points = TextEditingController(text: '1');
  int correct = 0;
  bool essay = false;
}

class _QuizQuestionsDialogState extends State<_QuizQuestionsDialog> {
  final List<_Q> _qs = [_Q()];

  @override
  void dispose() {
    for (final q in _qs) {
      q.text.dispose();
      for (final o in q.options) {
        o.dispose();
      }
      q.points.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>>? _build() {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < _qs.length; i++) {
      final q = _qs[i];
      final text = q.text.text.trim();
      if (text.isEmpty) return null;
      final points = int.tryParse(q.points.text.trim()) ?? 1;
      if (q.essay) {
        out.add({'type': 'essay', 'text': text, 'points': points});
        continue;
      }
      final opts = [for (final o in q.options) o.text.trim()];
      final nonEmpty = [for (var k = 0; k < opts.length; k++) if (opts[k].isNotEmpty) k];
      if (nonEmpty.length < 2 || !nonEmpty.contains(q.correct)) return null;
      out.add({
        'type': 'mcq',
        'text': text,
        'options': [for (final k in nonEmpty) opts[k]],
        'correct': nonEmpty.indexOf(q.correct),
        'points': points,
      });
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('أسئلة الاختبار'),
      content: SizedBox(
        width: 560,
        child: ListView(shrinkWrap: true, children: [
          for (var i = 0; i < _qs.length; i++) ...[
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _qs[i].text,
                  decoration: InputDecoration(labelText: 'السؤال ${i + 1}'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _qs[i].points,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الدرجة'),
                ),
              ),
            ]),
            Row(children: [
              const Text('مقالي'),
              Switch(
                value: _qs[i].essay,
                onChanged: (v) => setState(() => _qs[i].essay = v),
              ),
            ]),
            if (!_qs[i].essay)
              ...List.generate(4, (k) => Row(children: [
                    Radio<int>(
                      value: k,
                      groupValue: _qs[i].correct,
                      onChanged: (v) => setState(() => _qs[i].correct = v ?? 0),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _qs[i].options[k],
                        decoration: InputDecoration(labelText: 'اختيار ${k + 1}'),
                      ),
                    ),
                  ])),
            const Divider(height: 26),
          ],
          TextButton.icon(
            onPressed: () => setState(() => _qs.add(_Q())),
            icon: const Icon(Icons.add),
            label: const Text('أضف سؤال'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final qs = _build();
            if (qs == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('كل سؤال لازم يكون ليه نص، والاختيار من متعدد محتاج اختيارين وإجابة صح.')),
              );
              return;
            }
            Navigator.pop(context, qs);
          },
          child: const Text('إنشاء'),
        ),
      ],
    );
  }
}
