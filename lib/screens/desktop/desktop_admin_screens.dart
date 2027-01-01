// لوحة تحكم الإدارة على ويندوز — كل البيانات من دوال onCall (مفيش Firestore
// على ويندوز): adminOverviewStats / adminPendingContent / reviewDecision /
// adminListUsers / adminSetUserRole / adminSetUserStatus / adminSetUserVerification /
// adminBroadcastNotification / adminSessionLogs / adminApprovalLog / adminListFraudLog.
// أي قسم لسه دواله مش منشورة بيظهر «قيد التجهيز» بدل شاشة فاضية.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';
import 'desktop_admin_extras.dart';

class DesktopAdminScreen extends StatelessWidget {
  const DesktopAdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <({IconData icon, String title, String subtitle, String route, bool ready})>[
      (icon: Icons.fact_check_outlined, title: 'مراجعة المحتوى', subtitle: 'كورسات وأعمال واستفهامات قيد المراجعة', route: '/desktop-admin-review', ready: true),
      (icon: Icons.people_outline, title: 'المستخدمون', subtitle: 'بحث، أدوار، حظر، توثيق', route: '/desktop-admin-users', ready: true),
      (icon: Icons.campaign_outlined, title: 'إشعار جماعي', subtitle: 'لكل المستخدمين أو لفئة', route: '/desktop-admin-broadcast', ready: true),
      (icon: Icons.insights_outlined, title: 'إحصائيات وسجلات', subtitle: 'نظرة عامة وسجلات الجلسات والقرارات', route: '/desktop-admin-stats', ready: true),
      (icon: Icons.account_balance_outlined, title: 'المالية', subtitle: 'مدفوعات وإيصالات واسترداد وسحب', route: '/desktop-admin-finance', ready: true),
      (icon: Icons.badge_outlined, title: 'توثيق الهوية', subtitle: 'مراجعة مستندات التوثيق', route: '/desktop-admin-identity', ready: true),
      // W-48: تسجيلات المحاضرات وشكاوى الجلسات.
      (icon: Icons.video_library_outlined, title: 'تسجيلات المحاضرات', subtitle: 'مراجعة وحذف التسجيلات', route: '/desktop-admin-recordings', ready: true),
      (icon: Icons.report_gmailerrorred_outlined, title: 'شكاوى الجلسات', subtitle: 'حل شكاوى الجلسات', route: '/desktop-admin-complaints', ready: true),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('لوحة التحكم'), centerTitle: true),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final it = items[i];
          return Card(
            key: ValueKey('admin-${it.route}'),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.primaryLight,
                child: Icon(it.icon, color: AppColors.primaryDark),
              ),
              title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(it.ready ? it.subtitle : 'قيد التجهيز — مستني دوال السيرفر'),
              trailing: Icon(it.ready ? Icons.chevron_left : Icons.lock_clock),
              onTap: it.ready
                  ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _screenFor(it.route)))
                  : () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('القسم ده قيد التجهيز لحد ما دوال السيرفر تنزل.')),
                      ),
            ),
          );
        },
      ),
    );
  }

  Widget _screenFor(String route) => switch (route) {
        '/desktop-admin-review' => const DesktopAdminReviewScreen(),
        '/desktop-admin-users' => const DesktopAdminUsersScreen(),
        '/desktop-admin-broadcast' => const DesktopAdminBroadcastScreen(),
        '/desktop-admin-finance' => const DesktopAdminFinanceScreen(),
        '/desktop-admin-identity' => const DesktopAdminIdentityReviewScreen(),
        '/desktop-admin-recordings' => const DesktopAdminRecordingsScreen(),
        '/desktop-admin-complaints' => const DesktopAdminComplaintsScreen(),
        _ => const DesktopAdminStatsScreen(),
      };
}

/// هيكل موحّد لأقسام اللوحة: تحميل + خطأ + إعادة محاولة.
class _AdminBody extends StatefulWidget {
  const _AdminBody({super.key, required this.load, required this.builder, this.appBar});

  final Future<List<Widget>> Function() load;
  final PreferredSizeWidget? appBar;
  final Widget Function(BuildContext context, List<Widget> children) builder;

  @override
  State<_AdminBody> createState() => _AdminBodyState();
}

class _AdminBodyState extends State<_AdminBody> {
  bool _loading = true;
  String? _error;
  List<Widget> _children = const [];

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final c = await widget.load();
      if (!mounted) return;
      setState(() {
        _children = c;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل البيانات: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.appBar ??
          AppBar(
            title: const Text('لوحة التحكم'),
            centerTitle: true,
            actions: [IconButton(onPressed: _loading ? null : _run, icon: const Icon(Icons.refresh))],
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
                FilledButton(onPressed: _run, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        return widget.builder(context, _children);
      }),
    );
  }
}

List<Map<String, dynamic>> _list(dynamic raw) => (raw is List ? raw : const [])
    .whereType<Map>()
    .map((e) => e.cast<String, dynamic>())
    .toList();

/// التاريخ من مللي ثانية (أو نص/طابع زمني) بصيغة مقروءة. فاضي لو القيمة مش صالحة.
String _fmtMs(dynamic v) {
  final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  if (ms == null || ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// مراجعة المحتوى: كورسات/أعمال/استفهامات + قبول/رفض بنداء reviewDecision.
class DesktopAdminReviewScreen extends StatefulWidget {
  const DesktopAdminReviewScreen({super.key});

  @override
  State<DesktopAdminReviewScreen> createState() => _DesktopAdminReviewScreenState();
}

class _DesktopAdminReviewScreenState extends State<DesktopAdminReviewScreen> {
  final _actions = DesktopActionsService.instance;
  String _busy = '';

  Future<void> _decide(Map<String, dynamic> item, bool approve) async {
    final kind = (item['kind'] ?? 'course').toString();
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return;
    String reason = '';
    if (!approve) {
      final ctl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('سبب الرفض'),
          content: TextField(
            key: const ValueKey('admin-reject-reason'),
            controller: ctl,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(hintText: 'اكتب السبب (مطلوب)', border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('رفض')),
          ],
        ),
      );
      reason = ctl.text.trim();
      ctl.dispose();
      if (ok != true) return;
      if (reason.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('السبب مطلوب عند الرفض.')));
        return;
      }
    }
    setState(() => _busy = id);
    try {
      await _actions.call('reviewDecision', {
        'kind': kind,
        'id': id,
        'decision': approve ? 'approved' : 'rejected',
        if (reason.isNotEmpty) 'reason': reason,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve ? 'اتقبل المحتوى.' : 'اترفض المحتوى.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر تنفيذ القرار: $e'),
      ));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراجعة المحتوى'),
          centerTitle: true,
          bottom: const TabBar(tabs: [Tab(text: 'كورسات'), Tab(text: 'أعمال'), Tab(text: 'استفهامات')]),
        ),
        body: TabBarView(children: [
          _tab('course'),
          _tab('portfolio'),
          _tab('istifham'),
        ]),
      ),
    );
  }

  Widget _tab(String kind) => _AdminBody(
        key: ValueKey('admin-review-$kind'),
        load: () async {
          final r = await _actions.call('adminPendingContent', {'kind': kind});
          final items = _list(r['items'] ?? r['content']);
          if (items.isEmpty) {
            return const [Padding(padding: EdgeInsets.all(24), child: Text('مفيش محتوى مستني المراجعة.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)))];
          }
          return items.map((it) {
            final id = (it['id'] ?? '').toString();
            final title = (it['title'] ?? 'بدون عنوان').toString();
            final owner = (it['ownerName'] ?? it['instructorName'] ?? '').toString();
            final amount = it['amount'] ?? it['price'];
            return Card(
              key: ValueKey('admin-review-item-$id'),
              child: ListTile(
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text([
                  if (owner.isNotEmpty) owner,
                  if (amount is num) '${amount.toStringAsFixed(0)} ج.م',
                  if (it['category'] != null) it['category'].toString(),
                  if (it['status'] != null) it['status'].toString(),
                ].where((e) => e.isNotEmpty).join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(
                    key: ValueKey('admin-approve-$id'),
                    onPressed: _busy.isEmpty ? () => _decide({...it, 'kind': kind}, true) : null,
                    child: const Text('قبول'),
                  ),
                  TextButton(
                    key: ValueKey('admin-reject-$id'),
                    onPressed: _busy.isEmpty ? () => _decide({...it, 'kind': kind}, false) : null,
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('رفض'),
                  ),
                  if (_busy == id)
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
              ),
            );
          }).toList();
        },
        builder: (context, children) => ListView(padding: const EdgeInsets.all(12), children: children),
      );
}

/// المستخدمون: قائمة/بحث + تغيير الدور والحالة والتوثيق.
class DesktopAdminUsersScreen extends StatefulWidget {
  const DesktopAdminUsersScreen({super.key});

  @override
  State<DesktopAdminUsersScreen> createState() => _DesktopAdminUsersScreenState();
}

class _DesktopAdminUsersScreenState extends State<DesktopAdminUsersScreen> {
  final _actions = DesktopActionsService.instance;
  final _search = TextEditingController();
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;
  String _busy = '';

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

  Future<void> _load({bool search = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _search.text.trim();
      final r = await _actions.call(
        search && q.isNotEmpty ? 'adminSearchUsers' : 'adminListUsers',
        // adminSearchUsers بيقرا `q` (مش `query`)، وبيرفض أقل من ٣ حروف.
        {if (search && q.isNotEmpty) 'q': q},
      );
      final list = _list(r['users'] ?? r['items']);
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المستخدمين: $e';
        _loading = false;
      });
    }
  }

  Future<void> _act(String name, Map<String, dynamic> body, String done) async {
    final uid = (body['uid'] ?? '').toString();
    setState(() => _busy = uid);
    try {
      await _actions.call(name, body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر تنفيذ الطلب: $e'),
      ));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _openUser(Map<String, dynamic> u) async {
    final uid = (u['uid'] ?? u['id'] ?? '').toString();
    if (uid.isEmpty) return;
    final role = (u['role'] ?? '').toString();
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text((u['name'] ?? u['fullName'] ?? uid).toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
            subtitle: Text([role, (u['status'] ?? '').toString(), (u['email'] ?? '').toString()].where((e) => e.isNotEmpty).join(' · ')),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: Text(role == 'mufhem' ? 'تحويل لمستفهم' : 'تحويل لمُفهم'),
            onTap: () async {
              Navigator.pop(ctx);
              await _act('adminSetUserRole', {'uid': uid, 'role': role == 'mufhem' ? 'mustafhem' : 'mufhem'}, 'اتغير الدور.');
              await _load(search: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: Text((u['status'] ?? '') == 'blocked' ? 'فك الحظر' : 'حظر الحساب'),
            onTap: () async {
              Navigator.pop(ctx);
              final blocked = (u['status'] ?? '') == 'blocked';
              await _act('adminSetUserStatus', {'uid': uid, 'status': blocked ? 'active' : 'blocked'}, blocked ? 'اتفك الحظر.' : 'اتحظر الحساب.');
              await _load(search: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('تعليم الحساب كموثّق'),
            onTap: () async {
              Navigator.pop(ctx);
              await _act('adminSetUserVerification', {'uid': uid, 'verified': true}, 'اتعلم كموثّق.');
              await _load(search: true);
            },
          ),
          // W-48: حظر بسبب مكتوب (setUserBan) ومنح أدمن (grantAdmin).
          ListTile(
            key: ValueKey('admin-ban-$uid'),
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('حظر مع سبب وعدد أيام'),
            onTap: () async {
              Navigator.pop(ctx);
              final reason = TextEditingController();
              final days = TextEditingController(text: '7');
              final ok = await showDialog<bool>(
                context: context,
                builder: (dctx) => AlertDialog(
                  title: const Text('حظر الحساب'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(controller: reason, decoration: const InputDecoration(labelText: 'السبب')),
                    TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد الأيام')),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('حظر')),
                  ],
                ),
              );
              final reasonText = reason.text.trim();
              final daysN = int.tryParse(days.text.trim()) ?? 7;
              reason.dispose();
              days.dispose();
              if (ok != true || reasonText.isEmpty) return;
              await _act('setUserBan', {'uid': uid, 'reason': reasonText, 'days': daysN}, 'اتحظر الحساب.');
              await _load(search: true);
            },
          ),
          ListTile(
            key: ValueKey('admin-grant-$uid'),
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('منح صلاحية أدمن'),
            onTap: () async {
              Navigator.pop(ctx);
              final identifier = (u['publicId'] ?? u['email'] ?? uid).toString();
              final ok = await showDialog<bool>(
                context: context,
                builder: (dctx) => AlertDialog(
                  title: const Text('منح أدمن'),
                  content: Text('هيدّي صلاحية أدمن لـ «$identifier». متأكد؟'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('منح')),
                  ],
                ),
              );
              if (ok != true) return;
              await _act('grantAdmin', {'identifier': identifier, 'type': 'admin'}, 'اتمنح أدمن.');
              await _load(search: true);
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المستخدمون'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh))],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('admin-user-search'),
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'ابحث بالاسم أو الإيميل أو الرقم التعريفي',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _load(search: true),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _loading ? null : () => _load(search: true), child: const Text('بحث')),
          ]),
        ),
        Expanded(
          child: Builder(builder: (context) {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                ),
              );
            }
            if (_users.isEmpty) {
              return const Center(child: Text('مفيش نتايج.', style: TextStyle(color: AppColors.muted)));
            }
            return ListView.separated(
              itemCount: _users.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final u = _users[i];
                final uid = (u['uid'] ?? u['id'] ?? '').toString();
                return ListTile(
                  key: ValueKey('admin-user-$uid'),
                  leading: const CircleAvatar(backgroundColor: AppColors.primaryLight, child: Icon(Icons.person, color: AppColors.primaryDark)),
                  title: Text((u['name'] ?? u['fullName'] ?? uid).toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text([
                    (u['role'] ?? '').toString(),
                    (u['status'] ?? '').toString(),
                    (u['publicId'] ?? '').toString(),
                    (u['email'] ?? '').toString(),
                  ].where((e) => e.isNotEmpty).join(' · ')),
                  trailing: _busy == uid
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.chevron_left),
                  onTap: () => _openUser(u),
                );
              },
            );
          }),
        ),
      ]),
    );
  }
}

/// إشعار جماعي.
class DesktopAdminBroadcastScreen extends StatefulWidget {
  const DesktopAdminBroadcastScreen({super.key});

  @override
  State<DesktopAdminBroadcastScreen> createState() => _DesktopAdminBroadcastScreenState();
}

class _DesktopAdminBroadcastScreenState extends State<DesktopAdminBroadcastScreen> {
  final _actions = DesktopActionsService.instance;
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _audience = 'all';
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('العنوان والنص مطلوبين.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الإرسال'),
        content: Text('هيتبعت إشعار لـ${_audience == 'all' ? 'كل المستخدمين' : (_audience == 'mufhem' ? 'المفهمين' : 'المستفهمين')}.\nمفيش رجوع بعد الإرسال.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرسال')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await _actions.call('adminBroadcastNotification', {
        'title': title,
        'body': body,
        'audience': _audience,
      });
      if (!mounted) return;
      final sent = r['sent'];
      _title.clear();
      _body.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('اتبعت${sent is num ? ' لـ$sent مستخدم' : ''}.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر إرسال الإشعار: $e'),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إشعار جماعي'), centerTitle: true),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        TextField(
          key: const ValueKey('admin-broadcast-title'),
          controller: _title,
          decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('admin-broadcast-body'),
          controller: _body,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'النص', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('admin-broadcast-audience'),
          value: _audience,
          decoration: const InputDecoration(labelText: 'الجمهور', border: OutlineInputBorder()),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('كل المستخدمين')),
            DropdownMenuItem(value: 'mufhem', child: Text('المفهمين')),
            DropdownMenuItem(value: 'mustafhem', child: Text('المستفهمين')),
          ],
          onChanged: _busy ? null : (v) => setState(() => _audience = v ?? 'all'),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const ValueKey('admin-broadcast-send'),
          onPressed: _busy ? null : _send,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.send),
          label: const Text('إرسال'),
        ),
      ]),
    );
  }
}

/// إحصائيات وسجلات.
class DesktopAdminStatsScreen extends StatelessWidget {
  const DesktopAdminStatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = DesktopActionsService.instance;
    return _AdminBody(
      appBar: AppBar(title: const Text('إحصائيات وسجلات'), centerTitle: true),
      load: () async {
        final results = await Future.wait<dynamic>([
          _safe(() => actions.call('adminOverviewStats')),
          _safe(() => actions.call('adminSessionLogs')),
          _safe(() => actions.call('adminApprovalLog')),
          _safe(() => actions.call('adminListFraudLog')),
        ]);
        final stats = results[0] is Map ? (results[0] as Map).cast<String, dynamic>() : <String, dynamic>{};
        Map<String, dynamic> mapOf(dynamic v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
        final sessionsMap = mapOf(results[1]);
        final approvalsMap = mapOf(results[2]);
        final fraudMap = mapOf(results[3]);
        // أسماء السيرفر الرسمية: rows لسجل الجلسات، items لسجل القرارات، entries لسجل الاشتباه.
        final sessions = _list(sessionsMap['rows'] ?? sessionsMap['items'] ?? sessionsMap['logs']);
        final approvals = _list(approvalsMap['items'] ?? approvalsMap['logs']);
        final fraud = _list(fraudMap['entries'] ?? fraudMap['items'] ?? fraudMap['logs']);
        final summary = mapOf(sessionsMap['summary']);

        Widget section(String title, List<Map<String, dynamic>> rows, String Function(Map<String, dynamic>) line, {String note = ''}) => Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(note, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                  ],
                  const SizedBox(height: 6),
                  if (rows.isEmpty)
                    const Text('مفيش بيانات.', style: TextStyle(color: AppColors.muted, fontSize: 12.5))
                  else
                    ...rows.take(30).map((r) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text(line(r), style: const TextStyle(fontSize: 12.5, height: 1.4)),
                        )),
                ]),
              ),
            );

        String kv(Map<String, dynamic> m) => m.entries
            .where((e) => e.value is num || e.value is String)
            .map((e) => '${e.key}: ${e.value}')
            .join(' · ');

        return [
          if (stats.isNotEmpty)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              color: AppColors.primaryLight,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(kv(stats).isEmpty ? 'مفيش إحصائيات.' : kv(stats), style: const TextStyle(height: 1.6)),
              ),
            ),
          section(
            'سجل الجلسات',
            sessions,
            (r) => [
              _fmtMs(r['startedAt'] ?? r['createdAt']),
              (r['statusLabel'] ?? r['status'] ?? '').toString(),
              (r['title'] ?? '').toString(),
              if ((r['groupName'] ?? '').toString().isNotEmpty) (r['groupName']).toString(),
              if (r['attendedCount'] is num) '${r['attendedCount']} حاضر',
            ].where((e) => e.isNotEmpty).join(' · '),
            note: summary.isEmpty
                ? ''
                : 'الإجمالي: ${summary['total'] ?? 0} · جارية: ${summary['live'] ?? 0} · منتهية: ${summary['ended'] ?? 0} · لم تبدأ: ${summary['notStarted'] ?? 0}',
          ),
          section('سجل قرارات المراجعة', approvals, (r) => [
                _fmtMs(r['decidedAtMs']),
                (r['kindLabel'] ?? '').toString(),
                (r['title'] ?? '').toString(),
                (r['byName'] ?? '').toString(),
              ].where((e) => e.isNotEmpty).join(' · ')),
          section('سجل الاشتباه', fraud, (r) => [
                _fmtMs(r['lastAttemptAtMs'] ?? r['createdAtMs']),
                (r['lastAttemptKind'] ?? '').toString(),
                (r['ref'] ?? '').toString(),
                if (r['attempts'] is num) '${r['attempts']} محاولة',
                if (r['phones'] is num && (r['phones'] as num) > 0) '${r['phones']} هاتف',
              ].where((e) => e.isNotEmpty).join(' · ')),
        ];
      },
      builder: (context, children) => ListView(padding: const EdgeInsets.all(14), children: children),
    );
  }

  static Future<dynamic> _safe(Future<dynamic> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }
}

/// المالية: مدفوعات معلقة وإيصالات واستردادات وسحوبات، مع إجراءات المراجعة.
/// أسماء الحقول داخل العناصر بتختلف شوية بين الدوال، فالعرض بيتسامح مع الأسماء
/// الشائعة (id / paymentId / uid) والإجراء بيبعت المعرّف بالاسم اللي الدالة بتتوقعه.
class DesktopAdminFinanceScreen extends StatelessWidget {
  const DesktopAdminFinanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المالية'),
          centerTitle: true,
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'مدفوعات معلقة'),
              Tab(text: 'إيصالات'),
              Tab(text: 'استردادات'),
              Tab(text: 'سحوبات'),
            ],
          ),
        ),
        body: const TabBarView(children: [
          _FinanceList(fn: 'adminListPendingPayments', itemsKey: 'payments', idKey: 'paymentId', action: 'adminReviewPayment', actionLabel: 'مراجعة', approve: true),
          _FinanceList(fn: 'adminListPaymentReceipts', itemsKey: 'receipts', idKey: 'receiptId', action: 'adminReviewPayment', actionLabel: 'مراجعة', approve: true),
          _FinanceList(fn: 'adminListRefunds', itemsKey: 'refunds', idKey: 'refundId', action: 'adminDecideRefund', actionLabel: 'قرار', approve: true),
          _FinanceList(fn: 'adminListWithdrawals', itemsKey: 'withdrawals', idKey: 'withdrawalId', action: 'adminRejectPayout', actionLabel: 'رفض الصرف', approve: false),
        ]),
      ),
    );
  }
}

class _FinanceList extends StatefulWidget {
  const _FinanceList({
    required this.fn,
    required this.itemsKey,
    required this.idKey,
    required this.action,
    required this.actionLabel,
    required this.approve,
  });

  final String fn;
  final String itemsKey;
  final String idKey;
  final String action;
  final String actionLabel;
  final bool approve;

  @override
  State<_FinanceList> createState() => _FinanceListState();
}

class _FinanceListState extends State<_FinanceList> {
  final _actions = DesktopActionsService.instance;
  bool _loading = true;
  String? _error;
  String _busy = '';
  List<Map<String, dynamic>> _items = const [];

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
      final r = await _actions.call(widget.fn, const {});
      final raw = r[widget.itemsKey] ?? r['items'] ?? r['payments'] ?? r['receipts'] ?? r['refunds'] ?? r['withdrawals'];
      if (!mounted) return;
      setState(() {
        _items = (raw is List ? raw : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل البيانات: $e';
        _loading = false;
      });
    }
  }

  Future<void> _act(Map<String, dynamic> item) async {
    final id = (item[widget.idKey] ?? item['id'] ?? item['uid'] ?? '').toString();
    if (id.isEmpty) return;
    setState(() => _busy = id);
    try {
      await _actions.call(widget.action, {
        widget.idKey: id,
        'decision': widget.approve ? 'approved' : 'rejected',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتنفذ الطلب.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر تنفيذ الطلب: $e'),
      ));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(child: Text('مفيش عناصر.', style: TextStyle(color: AppColors.muted)));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, i) {
        final it = _items[i];
        final id = (it[widget.idKey] ?? it['id'] ?? it['uid'] ?? '').toString();
        final amount = it['amount'] ?? it['value'] ?? it['total'];
        return Card(
          key: ValueKey('finance-$id'),
          child: ListTile(
            title: Text((it['title'] ?? it['note'] ?? it['userName'] ?? id).toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              if (amount is num) '${amount.toStringAsFixed(0)} ج.م',
              (it['status'] ?? '').toString(),
              (it['createdAt'] ?? it['at'] ?? '').toString(),
            ].where((e) => e.isNotEmpty).join(' · ')),
            trailing: TextButton(
              onPressed: _busy.isEmpty ? () => _act(it) : null,
              child: _busy == id
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(widget.actionLabel),
            ),
          ),
        );
      },
    );
  }
}

/// مراجعة توثيق الهوية: قائمة الطلبات + قرار.
class DesktopAdminIdentityReviewScreen extends StatefulWidget {
  const DesktopAdminIdentityReviewScreen({super.key});

  @override
  State<DesktopAdminIdentityReviewScreen> createState() => _DesktopAdminIdentityReviewScreenState();
}

class _DesktopAdminIdentityReviewScreenState extends State<DesktopAdminIdentityReviewScreen> {
  final _actions = DesktopActionsService.instance;
  bool _loading = true;
  String? _error;
  String _busy = '';
  List<Map<String, dynamic>> _items = const [];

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
      final r = await _actions.call('adminGetIdentityDocs', const {});
      final raw = r['items'] ?? r['docs'] ?? r['requests'] ?? r['users'];
      if (!mounted) return;
      setState(() {
        _items = (raw is List ? raw : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل طلبات التوثيق: $e';
        _loading = false;
      });
    }
  }

  Future<void> _decide(Map<String, dynamic> item, bool approve) async {
    final uid = (item['uid'] ?? item['userId'] ?? item['id'] ?? '').toString();
    if (uid.isEmpty) return;
    setState(() => _busy = uid);
    try {
      await _actions.call('adminDecideIdentity', {'uid': uid, 'decision': approve ? 'approved' : 'rejected'});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve ? 'اتقبل التوثيق.' : 'اترفض التوثيق.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر تنفيذ القرار: $e'),
      ));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('توثيق الهوية'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
            ),
          );
        }
        if (_items.isEmpty) {
          return const Center(child: Text('مفيش طلبات توثيق.', style: TextStyle(color: AppColors.muted)));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, i) {
            final it = _items[i];
            final uid = (it['uid'] ?? it['userId'] ?? it['id'] ?? '').toString();
            return Card(
              key: ValueKey('identity-$uid'),
              child: ListTile(
                title: Text((it['name'] ?? it['fullName'] ?? uid).toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  (it['status'] ?? it['identityStatus'] ?? '').toString(),
                  (it['createdAt'] ?? it['submittedAt'] ?? '').toString(),
                ].where((e) => e.isNotEmpty).join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: _busy.isEmpty ? () => _decide(it, true) : null, child: const Text('قبول')),
                  TextButton(
                    onPressed: _busy.isEmpty ? () => _decide(it, false) : null,
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: const Text('رفض'),
                  ),
                  if (_busy == uid) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
              ),
            );
          },
        );
      }),
    );
  }
}

/// تبويب «شحن المحفظة» في المالية: طلبات الشحن من التطبيق (ويندوز وأندرويد).
/// الدوال: `adminListWalletTopUps {status?, limit?}` → {count, items:[{id, uid,
/// userName, amount, status, receiptKey, receiptUrl (موقّع ١٥ دقيقة وقت النداء),
/// createdAtMs, reviewedAtMs, reviewedBy, note}]}، و
/// `adminDecideWalletTopUp {id, decision:'approve'|'reject', note?}`.
/// بنستخدم `receiptUrl` الراجع من النداء مش المحفوظ، لأنه بيبقى منتهي بعد ٧ أيام.
class _WalletTopUpsList extends StatefulWidget {
  const _WalletTopUpsList();

  @override
  State<_WalletTopUpsList> createState() => _WalletTopUpsListState();
}

class _WalletTopUpsListState extends State<_WalletTopUpsList> {
  final _actions = DesktopActionsService.instance;

  List<Map<String, dynamic>> _items = const [];
  int _count = 0;
  bool _loading = true;
  String? _error;
  String _busyId = '';
  String _status = 'pending';
  int _limit = 100;

  static const _filters = <({String value, String label})>[
    (value: 'pending', label: 'معلقة'),
    (value: 'approved', label: 'مقبولة'),
    (value: 'rejected', label: 'مرفوضة'),
    (value: '', label: 'الكل'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : '$e';

  String _date(dynamic v) {
    final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (ms == null || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _statusLabel(String s) => switch (s) {
        'pending' => 'معلقة',
        'approved' => 'مقبولة',
        'rejected' => 'مرفوضة',
        '' => '—',
        _ => s,
      };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _actions.call('adminListWalletTopUps', {
        if (_status.isNotEmpty) 'status': _status,
        'limit': _limit,
      });
      final list = (r['items'] ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      final c = r['count'];
      if (!mounted) return;
      setState(() {
        _items = list;
        _count = c is num ? c.toInt() : list.length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل طلبات الشحن: ${_msg(e)}';
      });
    }
  }

  Future<void> _openReceipt(Map<String, dynamic> it) async {
    final raw = (it['receiptUrl'] ?? '').toString().trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الطلب مالوش إيصال.')));
      return;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('المتصفح مفتحش رابط الإيصال.')));
    }
  }

  Future<void> _decide(Map<String, dynamic> it, String decision) async {
    final id = (it['id'] ?? '').toString();
    if (id.isEmpty) return;
    final amount = it['amount'];
    String note = '';
    if (decision == 'reject') {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('رفض طلب الشحن'),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'سبب الرفض (مطلوب)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('رفض')),
          ],
        ),
      );
      note = ctrl.text.trim();
      ctrl.dispose();
      if (ok != true) return;
      if (note.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('سبب الرفض مطلوب.')));
        return;
      }
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('موافقة على الشحن'),
          content: Text('هيتضاف $amount ج.م لرصيد ${(it['userName'] ?? '').toString()} نهائيًا. متأكد؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('موافقة')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busyId = id);
    try {
      final r = await _actions.call('adminDecideWalletTopUp', {
        'id': id,
        'decision': decision,
        if (note.isNotEmpty) 'note': note,
      });
      final already = r['alreadyDone'] == true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(already
            ? 'الطلب ده اتقرر قبل كده.'
            : decision == 'approve'
                ? 'اتوافق على الشحن.'
                : 'اترفض الطلب.'),
      ));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر تنفيذ القرار: ${_msg(e)}')));
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          Expanded(
            child: Wrap(spacing: 8, children: [
              for (final f in _filters)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _status == f.value,
                  onSelected: (_) {
                    if (_status == f.value) return;
                    setState(() => _status = f.value);
                    _load();
                  },
                ),
            ]),
          ),
          Text('$_count طلب', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
      ),
      Expanded(
        child: Builder(builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                ]),
              ),
            );
          }
          if (_items.isEmpty) {
            return const Center(child: Text('مفيش طلبات شحن في الحالة دي.', style: TextStyle(color: AppColors.muted)));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final it = _items[i];
              final id = (it['id'] ?? '').toString();
              final status = (it['status'] ?? '').toString();
              final pending = status == 'pending';
              final note = (it['note'] ?? '').toString().trim();
              return Card(
                key: ValueKey('admin-topup-$id'),
                child: ListTile(
                  leading: const Icon(Icons.add_card_outlined, color: AppColors.primaryDark),
                  title: Text('${it['amount'] ?? ''} ج.م — ${(it['userName'] ?? '').toString()}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([
                    _statusLabel(status),
                    _date(it['createdAtMs']),
                    if (note.isNotEmpty) 'ملاحظة: $note',
                  ].where((e) => e.isNotEmpty).join(' · ')),
                  trailing: _busyId == id
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          TextButton.icon(
                            key: ValueKey('admin-topup-receipt-$id'),
                            onPressed: () => _openReceipt(it),
                            icon: const Icon(Icons.receipt_long_outlined, size: 18),
                            label: const Text('الإيصال'),
                          ),
                          if (pending) ...[
                            TextButton(
                              key: ValueKey('admin-topup-approve-$id'),
                              onPressed: () => _decide(it, 'approve'),
                              child: const Text('موافقة'),
                            ),
                            TextButton(
                              key: ValueKey('admin-topup-reject-$id'),
                              onPressed: () => _decide(it, 'reject'),
                              style: TextButton.styleFrom(foregroundColor: Colors.red),
                              child: const Text('رفض'),
                            ),
                          ],
                        ]),
                ),
              );
            },
          );
        }),
      ),
    ]);
  }
}
