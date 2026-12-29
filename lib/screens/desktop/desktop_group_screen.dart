// شاشة المجموعة وشاشة الاستفهام على سطح المكتب: بيانات من دوال السيرفر
// (desktopGroup / desktopIstifham) بدل Firestore.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_agora_service.dart';
import '../../services/auth_state.dart';
import '../agora_meeting_room.dart';
import 'desktop_pdf_screen.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';
import 'desktop_istifham_pay_screen.dart';
import 'desktop_session_feedback.dart';
import '../../desktop/playback_policy_guard.dart';

class DesktopGroupScreen extends StatefulWidget {
  const DesktopGroupScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<DesktopGroupScreen> createState() => _DesktopGroupScreenState();
}

class _DesktopGroupScreenState extends State<DesktopGroupScreen> {
  final _api = DesktopApiService();
  Map<String, dynamic>? _group;
  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _videos = const [];
  List<Map<String, dynamic>> _files = const [];
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _quizzes = const [];
  bool _loading = true;
  String? _error;

  /// §8.4: التسجيل مش متاح في الجلسة اللي المستخدم دخلها.
  bool _recordingUnavailable = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// W-23: بدء جلسة مجموعة من ويندوز (عنوان + وقت + مدة) ثم فتح غرفة Agora.
  Future<void> _startGroupSession() async {
    final titleCtrl = TextEditingController(text: 'جلسة ${DateTime.now().day}/${DateTime.now().month}');
    final durCtrl = TextEditingController(text: '60');
    var startsAt = DateTime.now().add(const Duration(minutes: 5));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('ابدأ جلسة'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'عنوان الجلسة')),
            const SizedBox(height: 8),
            TextField(
              controller: durCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'المدة بالدقايق'),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text('البداية: ${startsAt.hour.toString().padLeft(2, '0')}:${startsAt.minute.toString().padLeft(2, '0')}')),
              TextButton(
                onPressed: () async {
                  final picked = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(startsAt));
                  if (picked != null) {
                    setSt(() => startsAt = DateTime(startsAt.year, startsAt.month, startsAt.day, picked.hour, picked.minute));
                  }
                },
                child: const Text('غيّر الوقت'),
              ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ابدأ')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final minutes = int.tryParse(durCtrl.text.trim()) ?? 60;
    if (titleCtrl.text.trim().isEmpty) return;
    try {
      final r = await _api.call('startGroupSession', {
        'groupId': widget.groupId,
        'title': titleCtrl.text.trim(),
        'startsAt': startsAt.toUtc().toIso8601String(),
        'durationMin': minutes,
      });
      if (!mounted) return;
      await _load();
      final id = (r['sessionId'] ?? r['id'] ?? (r['session'] is Map ? (r['session'] as Map)['id'] : '')).toString();
      if (id.isNotEmpty && mounted) {
        await _joinSession(<String, dynamic>{'id': id, 'title': titleCtrl.text.trim(), 'status': 'live'});
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر بدء الجلسة: $e'),
      ));
    }
  }

  /// W-23: إنهاء الجلسة للجميع.
  Future<void> _endGroupSession(String sessionId) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنهاء الجلسة للجميع؟'),
        content: const Text('الجلسة هتتقفل عند كل الموجودين.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنهاء')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await _api.call('endGroupSession', {'groupId': widget.groupId, 'sessionId': sessionId});
      if (!mounted) return;
      // W-47: بعد الجلسة — تقييم/شكوى.
      await SessionFeedback.showRating(context, sessionId);
      if (mounted) await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إنهاء الجلسة: $e'),
      ));
    }
  }

  /// هل الحساب الحالي صاحب المجموعة أو مشرف؟ (بيتحكم في أزرار الاشتراك والرصيد)
  bool get _isOwnerOrAdmin {
    final g = _group ?? const <String, dynamic>{};
    final role = (g['myRole'] ?? g['role'] ?? '').toString().toLowerCase();
    if (role == 'owner' || role == 'admin' || role == 'moderator') return true;
    if (g['isOwner'] == true || g['isAdmin'] == true) return true;
    return false;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.groupDetail(widget.groupId);
      List<Map<String, dynamic>> l(String k) =>
          (data[k] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _group = (data['group'] as Map?)?.cast<String, dynamic>() ?? const {};
        _members = l('members');
        _videos = l('videos');
        _files = l('files');
        _sessions = l('sessions');
        _quizzes = l('quizzes');
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المجموعة: $e';
        _loading = false;
      });
    }
  }

  /// دخول جلسة المجموعة: توكن من Cloudflare Worker بالتوكن بتاع الجلسة، وبعدها
  /// نفس شاشة الاجتماع المشتركة (Agora) اللي الموبايل بيستخدمها.
  Future<void> _joinSession(Map<String, dynamic> session) async {
    final sessionId = (session['id'] ?? '').toString();
    if (sessionId.isEmpty) return;
    // §6.3: إشعار التسجيل قبل الدخول. لو التسجيل مش متاح في الجلسة دي،
    // يظهر تحذير §8.4 صريح والجلسة بتكمل.
    final recordingOn = session['recording'] != false && session['recordingAvailable'] != false;
    // نص إشعار التسجيل بييجي من getLegal (حقل recordingNoticeText) لو موجود،
    // وإلا بنستخدم النص المكتوب في التطبيق.
    var noticeText = '';
    try {
      final n = await DesktopApiService().call('getRecordingNotice', {
        'groupId': widget.groupId,
        'sessionId': sessionId,
      });
      final t = (n['noticeText'] ?? '').toString();
      if (t.trim().isNotEmpty) noticeText = t.trim();
    } catch (_) {}
    if (noticeText.isEmpty) {
      try {
        final legal = await DesktopApiService().call('getLegal');
        final t = (legal['recordingNoticeText'] ?? legal['recording_notice_text'] ?? '').toString();
        if (t.trim().isNotEmpty) noticeText = t.trim();
      } catch (_) {}
    }
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('desktop-session-recording-notice'),
        title: Text(recordingOn ? 'الجلسة دي بتتسجل' : 'التسجيل غير متاح في الجلسة دي'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            recordingOn
                ? (noticeText.isNotEmpty
                    ? noticeText
                    : 'الجلسة وتسجيلاتها بتتسجل على السيرفر، والعلامة المائية باسمك ورقمك ظاهرة على الفيديو. '
                        'التسجيل بيتم من مسار الوسائط نفسه، ونافذة التطبيق مستثناة من تسجيل الشاشة.')
                : DesktopRecordingUnavailableNote.text,
            style: const TextStyle(height: 1.6),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('إلغاء')),
          FilledButton(
            key: const ValueKey('desktop-session-recording-accept'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('دخول الجلسة'),
          ),
        ],
      ),
    );
    if (proceed != true) return;
    if (!recordingOn) _recordingUnavailable = true;
    try {
      final d = await DesktopAgoraService.instance.groupToken(widget.groupId, sessionId);
      final appId = (d['appId'] ?? '').toString().trim();
      final channel = (d['channel'] ?? '').toString().trim();
      final token = (d['token'] ?? '').toString().trim();
      final uidValue = d['uid'];
      final agoraUid = uidValue is num ? uidValue.toInt() : int.tryParse('$uidValue') ?? 0;
      if (appId.isEmpty || channel.isEmpty || token.isEmpty || agoraUid <= 0) {
        throw Exception('بيانات الاجتماع مش مكتملة من السيرفر.');
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => AgoraMeetingRoom(
            appId: appId,
            channel: channel,
            token: token,
            uid: agoraUid,
            displayName: AuthState.displayName.value.isEmpty ? 'مستخدم' : AuthState.displayName.value,
            moderator: d['moderator'] == true,
            groupId: widget.groupId,
            sessionId: sessionId,
            // §6.3: لو التسجيل مش متاح، بنبلّغ الغرفة عشان تعرض التحذير.
            record: recordingOn,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر دخول الجلسة: $e'),
      ));
    }
  }

  /// ملفات المجموعة بتفتح بالرابط الموقّع من getGroupMediaUrl (صلاحية قصيرة)،
  /// وبعدها العارض الداخلي بالعلامة المائية.
  Future<void> _openGroupFile(Map<String, dynamic> f) async {
    final id = (f['id'] ?? '').toString();
    if (id.isEmpty) return;
    final title = (f['title'] ?? f['name'] ?? 'ملف المجموعة').toString();
    try {
      final r = await DesktopActionsService.instance.call('getGroupMediaUrl', {
        'groupId': widget.groupId,
        'kind': 'files',
        'id': id,
      });
      final url = (r['url'] ?? '').toString();
      if (url.isEmpty) throw Exception('الرابط مش متاح دلوقتي.');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DesktopPdfScreen(
          courseId: widget.groupId,
          fileId: id,
          title: title,
          kind: 'group',
          signedUrl: url,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر فتح الملف: $e'),
      ));
    }
  }

  /// دعوة طالب بالرقم التعريفي (٨ حروف/أرقام) — نفس sendGroupInvite في الويب.
  Future<void> _invite() async {
    final controller = TextEditingController();
    final publicId = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('دعوة طالب للمجموعة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('اكتب الرقم التعريفي للطالب (٨ حروف أو أرقام إنجليزية صغيرة).',
              style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('group-invite-public-id'),
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'الرقم التعريفي', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            key: const ValueKey('group-invite-send'),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('إرسال الدعوة'),
          ),
        ],
      ),
    );
    if (publicId == null || publicId.isEmpty || !mounted) return;
    try {
      final r = await DesktopActionsService.instance.call('sendGroupInvite', {
        'groupId': widget.groupId,
        'publicId': publicId.toLowerCase(),
      });
      if (!mounted) return;
      final to = (r['toName'] ?? '').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(to.isEmpty ? 'اتبعتت الدعوة.' : 'اتبعتت الدعوة لـ$to.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الدعوة: $e'),
      ));
    }
  }

  /// DSK-09: حالة تشغيل المجموعة من السيرفر بتتقرا مرة واحدة قبل طلب الفيديو.
  Future<void> _openGroupVideo(dynamic videoId) async {
    final id = (videoId ?? '').toString();
    if (id.isEmpty) return;
    final guard = await PlaybackPolicyGuard.check(kind: 'group', id: widget.groupId);
    if (!mounted) return;
    if (guard.isAllowed) {
      await context.push('/desktop-group-video/${widget.groupId}/$id');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: guard.block == PlaybackBlock.androidOnly
              ? DesktopRejectionScreen.androidOnlyCourse()
              : DesktopRejectionScreen.notEntitled(onBack: () => Navigator.of(ctx).pop()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = (_group?['name'] ?? '').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(name.isEmpty ? 'المجموعة' : name),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          // W-44: إدارة المجموعة (مالك/مشرف بس).
          if (_isOwnerOrAdmin)
            IconButton(
              key: const ValueKey('desktop-group-admin'),
              tooltip: 'إدارة المجموعة',
              onPressed: _loading ? null : () async {
                await context.push('/desktop-group-admin/${widget.groupId}');
                if (mounted) _load();
              },
              icon: const Icon(Icons.settings_outlined),
            ),
          IconButton(
            key: const ValueKey('desktop-group-invite'),
            tooltip: 'دعوة طالب بالرقم التعريفي',
            onPressed: _loading ? null : _invite,
            icon: const Icon(Icons.person_add_alt_1),
          ),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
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
                  OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
                ]),
              ),
            );
          }
          final ownerName = (_group?['ownerName'] ?? '').toString();
          final count = _group?['memberCount'];
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (ownerName.isNotEmpty)
                Text('المُفهم: $ownerName', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
              // W-16: صاحب المجموعة/المشرف يشترك في شريحة ويحجز جلسات من ويندوز.
              if (_isOwnerOrAdmin) ...[
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.push('/desktop-group-subscription/${widget.groupId}'),
                      icon: const Icon(Icons.card_membership_outlined, size: 18),
                      label: const Text('الاشتراك'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.push('/desktop-session-credits/${widget.groupId}'),
                      icon: const Icon(Icons.timer_outlined, size: 18),
                      label: const Text('رصيد الجلسات'),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 14),
              _section('الأعضاء (${_members.length})', [
                ..._members.map((m) => ListTile(
                      key: ValueKey('desktop-group-member-${m['id']}'),
                      dense: true,
                      leading: const Icon(Icons.person_outline),
                      title: Text((m['name'] ?? '').toString()),
                      subtitle: Text((m['publicId'] ?? '').toString()),
                    )),
                if (_members.isEmpty) const _Empty('مفيش أعضاء ظاهرين'),
              ]),
              _section('الفيديوهات (${_videos.length})', [
                ..._videos.map((v) => ListTile(
                      key: ValueKey('desktop-group-video-${v['id']}'),
                      leading: const Icon(Icons.play_circle_fill, color: AppColors.primaryDark),
                      title: Text((v['title'] ?? '').toString()),
                      trailing: (v['hasFile'] == true) ? const Icon(Icons.chevron_left) : const Text('لسه'),
                      onTap: (v['hasFile'] == true) ? () => _openGroupVideo(v['id']) : null,
                    )),
                if (_videos.isEmpty) const _Empty('مفيش فيديوهات لسه'),
              ]),
              _section('الملفات (${_files.length})', [
                ..._files.map((f) => ListTile(
                      key: ValueKey('desktop-group-file-${f['id']}'),
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text((f['title'] ?? f['name'] ?? '').toString()),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _openGroupFile(f),
                    )),
                if (_files.isEmpty) const _Empty('مفيش ملفات لسه'),
              ]),
              _section('الاختبارات', [
                ListTile(
                  key: const ValueKey('desktop-group-quizzes'),
                  leading: const Icon(Icons.quiz_outlined, color: AppColors.primaryDark),
                  title: const Text('اختبارات المجموعة'),
                  subtitle: Text(_quizzes.isEmpty ? 'افتح القائمة' : '${_quizzes.length} اختبار'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.push(
                      '/desktop-group-quizzes/${widget.groupId}?name=${Uri.encodeComponent((_group?['name'] ?? '').toString())}'),
                ),
              ]),
              _section('الجلسات (${_sessions.length})', [
                // §8.4: تحذير إن التسجيل مش متاح — بيظهر بعد دخول جلسة من غير تسجيل.
                if (_recordingUnavailable)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: DesktopRecordingUnavailableNote(compact: true),
                  ),
                // W-23: المفهم يبدأ جلسة من ويندوز بدل ما يفتح الموبايل.
                if (_isOwnerOrAdmin)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.icon(
                        onPressed: _startGroupSession,
                        icon: const Icon(Icons.video_call, size: 18),
                        label: const Text('ابدأ جلسة'),
                      ),
                    ),
                  ),
                ..._sessions.map((s) {
                  final live = (s['status'] ?? '') == 'live';
                  return ListTile(
                    key: ValueKey('desktop-group-session-${s['id']}'),
                    leading: const Icon(Icons.videocam_outlined),
                    title: Text((s['title'] ?? '').toString()),
                    subtitle: Text(arabicStatus((s['status'] ?? '').toString())),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton.icon(
                        key: ValueKey('desktop-join-session-${s['id']}'),
                        onPressed: () => _joinSession(s),
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('دخول'),
                      ),
                      if (_isOwnerOrAdmin && live)
                        TextButton.icon(
                          onPressed: () => _endGroupSession((s['id'] ?? '').toString()),
                          icon: const Icon(Icons.stop_circle_outlined, size: 18),
                          label: const Text('إنهاء للجميع'),
                        ),
                      // W-47 (بند ٤): مشاهدة تسجيل الجلسة من ويندوز.
                      if (!live)
                        TextButton.icon(
                          key: ValueKey('desktop-watch-recording-${s['id']}'),
                          onPressed: () => context.push(
                            '/desktop-recording/${s['id']}?title=${Uri.encodeQueryComponent((s['title'] ?? '').toString())}',
                          ),
                          icon: const Icon(Icons.play_circle_outline, size: 18),
                          label: const Text('شاهد التسجيل'),
                        ),
                    ]),
                  );
                }),
                if (_sessions.isEmpty) const _Empty('مفيش جلسات مجدولة'),
              ]),
              if (count is num)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('عدد الأعضاء المسجّل: $count', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
            ...children,
            const SizedBox(height: 6),
          ]),
        ),
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
        child: Text(text, style: const TextStyle(color: AppColors.muted)),
      );
}

class DesktopIstifhamScreen extends StatefulWidget {
  const DesktopIstifhamScreen({super.key, required this.istifhamId});
  final String istifhamId;

  @override
  State<DesktopIstifhamScreen> createState() => _DesktopIstifhamScreenState();
}

class _DesktopIstifhamScreenState extends State<DesktopIstifhamScreen> {

  /// دخول اجتماع الاستفهام (Agora) بتوكن من الـWorker.
  Future<void> _joinIstifhamMeeting() async {
    // §8.2: حارس التشغيل للاستفهام — لو الحالة «موبايل فقط» بنعرض شاشة الرفض
    // قبل أي طلب لبيانات الاجتماع.
    final guard = await PlaybackPolicyGuard.check(kind: 'istifham', id: widget.istifhamId);
    if (!mounted) return;
    if (!guard.isAllowed) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: DesktopRejectionScreen.androidOnlyIstifham(),
          ),
        ),
      );
      return;
    }
    try {
      final d = await DesktopAgoraService.instance.meetingToken(widget.istifhamId);
      final appId = (d['appId'] ?? '').toString().trim();
      final channel = (d['channel'] ?? '').toString().trim();
      final token = (d['token'] ?? '').toString().trim();
      final uidValue = d['uid'];
      final agoraUid = uidValue is num ? uidValue.toInt() : int.tryParse('$uidValue') ?? 0;
      if (appId.isEmpty || channel.isEmpty || token.isEmpty || agoraUid <= 0) {
        throw Exception('بيانات الاجتماع مش مكتملة من السيرفر.');
      }
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => AgoraMeetingRoom(
            appId: appId,
            channel: channel,
            token: token,
            uid: agoraUid,
            displayName: AuthState.displayName.value.isEmpty ? 'مستخدم' : AuthState.displayName.value,
            moderator: d['moderator'] == true,
            requestId: widget.istifhamId,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر دخول الاجتماع: $e'),
      ));
    }
  }


  final _api = DesktopApiService();
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _offers = const [];
  bool _loading = true;
  String? _error;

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
      final data = await _api.istifhamDetail(widget.istifhamId);
      if (!mounted) return;
      setState(() {
        _data = (data['istifham'] as Map?)?.cast<String, dynamic>() ?? const {};
        _offers = (data['offers'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الاستفهام: $e';
        _loading = false;
      });
    }
  }

  /// W-47: إنهاء الاستفهام (للمُفهّم) — الحالة تبقى completed.
  Future<void> _complete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنهاء الاستفهام؟'),
        content: const Text('الطلب هيتقفل كـ completed بعد إنهاء الجلسة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنهاء')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DesktopActionsService.instance.call('completeIstifham', {'requestId': widget.istifhamId});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتقفل الاستفهام.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إنهاء الاستفهام: $e'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = (_data?['title'] ?? '').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(title.isEmpty ? 'الاستفهام' : title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          // W-47: شكوى على الجلسة من نفس الشاشة.
          IconButton(
            key: const ValueKey('desktop-istifham-complaint'),
            tooltip: 'شكوى على الجلسة',
            onPressed: () => SessionFeedback.fileComplaint(context, widget.istifhamId),
            icon: const Icon(Icons.report_gmailerrorred_outlined),
          ),
          // «إنهاء الاستفهام» للمُفهّم (completeIstifham).
          if ((_data?['role'] ?? '').toString() == 'mufhem')
            TextButton(
              key: const ValueKey('desktop-istifham-complete'),
              onPressed: _loading ? null : _complete,
              child: const Text('إنهاء الاستفهام'),
            ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
          }
          final d = _data ?? const {};
          final desc = (d['description'] ?? '').toString();
          final status = (d['status'] ?? '').toString();
          final role = (d['role'] ?? '').toString();
          final amount = d['amount'];
          // W-70: زر «دخول الاجتماع» مش لكل حد. بيظهر بس للمستفهم صاحب الاستفهام
          // أو للمُفهّم اللي عرضه اتقبل، وبعد ما الدفع يتأكد. السيرفر بيرجّع role
          // منسوب للطلب (mustafhem|mufhem|admin) مع paid/paymentStatus.
          final paidFlag = d['paid'] == true ||
              const {'paid', 'completed', 'confirmed', 'success'}
                  .contains((d['paymentStatus'] ?? '').toString().toLowerCase());
          final participant = role == 'mustafhem' || role == 'mufhem';
          final meetingScheduled =
              (d['meetingTime'] ?? '').toString().isNotEmpty || d['meetingActive'] == true;
          final canJoinMeeting = participant && paidFlag && meetingScheduled;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (desc.isNotEmpty) Text(desc, style: const TextStyle(height: 1.6)),
              const SizedBox(height: 14),
              _row('الحالة', arabicStatus(status)),
              _row('دوري', role == 'mufhem' ? 'مُفهّم' : (role == 'mustafhem' ? 'مستفهم' : 'إدارة')),
              if (amount is num && amount > 0) _row('المبلغ', '$amount ج.م'),
              if ((d['meetingTime'] ?? '').toString().isNotEmpty) _row('ميعاد الجلسة', d['meetingTime'].toString()),
              // اجتماع الاستفهام: توكن من Worker بـmeetingToken ثم شاشة الاجتماع.
              // W-70: للمشاركين المدفوعين بس (مستفهم صاحب الاستفهام أو مُفهّم مقبول).
              if (canJoinMeeting)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      key: const ValueKey('desktop-istifham-join-meeting'),
                      onPressed: () => _joinIstifhamMeeting(),
                      icon: const Icon(Icons.video_call_outlined),
                      label: const Text('دخول الاجتماع'),
                    ),
                  ),
                ),
              if (role == 'mufhem')
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      key: const ValueKey('desktop-istifham-offer-btn'),
                      onPressed: () => context.push(
                        '/desktop-istifham-offer/${widget.istifhamId}?title=${Uri.encodeComponent(title)}',
                      ),
                      icon: const Icon(Icons.local_offer_outlined),
                      label: const Text('قدّم عرض'),
                    ),
                  ),
                ),
              const SizedBox(height: 18),
              Text('العروض (${_offers.length})', style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              if (_offers.isEmpty)
                const Padding(padding: EdgeInsets.all(12), child: Text('مفيش عروض على الطلب ده.', style: TextStyle(color: AppColors.muted))),
              ..._offers.map((o) {
                final offerStatus = (o['status'] ?? '').toString();
                final reqStatus = ((_data?['istifham'] as Map?)?['status'] ?? '').toString();
                final canPay = (offerStatus.isEmpty || offerStatus == 'pending') &&
                    (reqStatus.isEmpty || reqStatus == 'open');
                final amount = o['amount'];
                return Card(
                  key: ValueKey('desktop-offer-${o['id']}'),
                  child: Column(children: [
                    ListTile(
                      leading: const Icon(Icons.local_offer_outlined, color: AppColors.primaryDark),
                      title: Text((o['mufhemName'] ?? '').toString()),
                      subtitle: Text((o['note'] ?? '').toString()),
                      trailing: Text(amount is num ? '${amount} ج.م' : ''),
                    ),
                    if (canPay)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FilledButton.icon(
                            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
                              builder: (_) => DesktopIstifhamPayScreen(
                                offerId: (o['id'] ?? '').toString(),
                                requestId: widget.istifhamId,
                                amount: amount is num ? amount : num.tryParse('$amount') ?? 0,
                                currency: (o['currency'] ?? 'EGP').toString(),
                                groupId: widget.istifhamId,
                                offerType: (o['type'] ?? '').toString(),
                                durationLabel: (o['duration'] ?? '').toString(),
                              ),
                            )),
                            icon: const Icon(Icons.payments_outlined, size: 18),
                            label: const Text('اقبل وادفع'),
                          ),
                        ),
                      ),
                  ]),
                );
              }),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // الليبل على اليمين بعرض ثابت، والقيمة جنبه — مش على أقصى الشمال.
            SizedBox(
              width: 140,
              child: Text(label, textAlign: TextAlign.start,
                  style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value, textAlign: TextAlign.start,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
}
