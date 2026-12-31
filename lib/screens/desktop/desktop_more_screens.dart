// شاشات سطح المكتب الإضافية: الإشعارات، المفضلة، الشهادات، وحسابي.
// كلها بتقرا من دوال السيرفر بـBearer token (desktopFeed / getMyCertificates /
// desktopBootstrap) لأن مفيش Firestore على ويندوز.
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/certificate_service.dart';

import '../../services/desktop_api_service.dart';
import '../../services/role_service.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_routes.dart';
import '../../services/auth_state.dart';
import '../../services/rest_auth_service.dart';
import '../../services/viewer_identity.dart';
import '../../theme/app_theme.dart';
import 'desktop_account_screens.dart';
import 'desktop_tabs.dart';

/// أزرار الإشعارات وحسابي — بتتحط في AppBar تابات سطح المكتب.
List<Widget> desktopAppBarActions(BuildContext context) => [
      // تبديل الوضع (مفهم/مستفهم) جنب الإشعارات، وبعده الرسائل، وبعده حسابي.
      const DesktopRoleToggleButton(),
      const DesktopMessagesButton(),
      IconButton(
        key: const ValueKey('desktop-open-notifications'),
        tooltip: 'الإشعارات',
        icon: const Icon(Icons.notifications_none),
        onPressed: () => context.push('/desktop-notifications'),
      ),
      IconButton(
        key: const ValueKey('desktop-open-account'),
        tooltip: 'حسابي',
        icon: const Icon(Icons.person_outline),
        onPressed: () => context.push('/desktop-account'),
      ),
    ];

/// أيقونة الرسائل في شريط العنوان مع شارة عدد غير المقروء (directChatUnreadCount).
class DesktopMessagesButton extends StatefulWidget {
  const DesktopMessagesButton({super.key});

  @override
  State<DesktopMessagesButton> createState() => _DesktopMessagesButtonState();
}

class _DesktopMessagesButtonState extends State<DesktopMessagesButton> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await DesktopActionsService.instance.call('directChatUnreadCount', const {});
      final c = r['count'];
      final n = c is num ? c.toInt() : int.tryParse('$c') ?? 0;
      if (!mounted) return;
      setState(() => _unread = n < 0 ? 0 : n);
    } catch (_) {
      // من غير شبكة أو قبل نشر الدالة: الشارة تفضل مخفية والزر شغال.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          key: const ValueKey('desktop-open-messages'),
          tooltip: 'الرسائل',
          icon: const Icon(Icons.chat_bubble_outline),
          onPressed: () async {
            await context.push('/desktop-messages');
            _load();
          },
        ),
        if (_unread > 0)
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  _unread > 99 ? '٩٩+' : '$_unread',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// زر تبديل الوضع في شريط العنوان: بيعرض الوضع الحالي ويبدّل بين مفهم/مستفهم
/// بنفس دالة السيرفر desktopRole اللي شاشة «حسابي» بتستخدمها.
class DesktopRoleToggleButton extends StatefulWidget {
  const DesktopRoleToggleButton({super.key});

  @override
  State<DesktopRoleToggleButton> createState() => _DesktopRoleToggleButtonState();
}

class _DesktopRoleToggleButtonState extends State<DesktopRoleToggleButton> {
  String _role = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await DesktopApiService().myRole();
      if (!mounted) return;
      // role / mode / accountType — roleOf بيغطي التلاتة.
      final role = RoleService.roleOf(r);
      setState(() => _role = role);
      if (role.isNotEmpty) AuthState.role.value = role;
    } catch (_) {
      // من غير شبكة: الزر بيفضل يظهر بالوضع المحفوظ.
    }
  }

  Future<void> _toggle() async {
    final target = _role == 'mufhem' ? 'mustafhem' : 'mufhem';
    setState(() => _busy = true);
    try {
      await DesktopApiService().setRole(target);
      if (!mounted) return;
      setState(() => _role = target);
      AuthState.role.value = target;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(target == 'mufhem' ? 'بقيت في وضع المُفهم' : 'بقيت في وضع المستفهم')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is DesktopApiException ? e.message : 'تعذّر تبديل الوضع')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMufhem = _role == 'mufhem';
    final label = _role.isEmpty ? 'الوضع' : (isMufhem ? 'مُفهّم' : 'مستفهم');
    return TextButton.icon(
      key: const ValueKey('desktop-role-toggle'),
      onPressed: _busy ? null : _toggle,
      icon: _busy
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.swap_horiz),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      style: TextButton.styleFrom(foregroundColor: AppColors.primaryDark),
    );
  }
}

class DesktopNotificationsScreen extends StatefulWidget {
  const DesktopNotificationsScreen({super.key});

  @override
  State<DesktopNotificationsScreen> createState() => _DesktopNotificationsScreenState();
}

class _DesktopNotificationsScreenState extends State<DesktopNotificationsScreen> {
  int _nonce = 0;
  bool _busy = false;

  /// نفس زر الموبايل: تحويل كل الإشعارات لمقروءة (دالة السيرفر markNotificationsRead).
  Future<void> _markAll() async {
    setState(() => _busy = true);
    try {
      final n = await DesktopActionsService.instance.markNotificationsRead();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(n > 0 ? 'اتحدد $n إشعار كمقروء' : 'كل الإشعارات مقروءة بالفعل')),
      );
      setState(() {
        _nonce++;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is DesktopApiException ? e.message : 'تعذّر تحديث الإشعارات')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopList(
      key: ValueKey('desktop-notifications-$_nonce'),
      keyPrefix: 'desktop-notifications',
      title: 'الإشعارات',
      emptyText: 'مفيش إشعارات لسه.',
      extraActions: [
        IconButton(
          key: const ValueKey('desktop-notifications-mark-all'),
          tooltip: 'تحديد الكل كمقروء',
          onPressed: _busy ? null : _markAll,
          icon: const Icon(Icons.done_all),
        ),
      ],
      load: () async {
        final data = await DesktopApiService().feed(section: 'notifications');
        return _items(data['notifications']);
      },
      // «عرض التفاصيل»: بنعلّمه مقروء وبعدين نفتح الشاشة اللي الإشعار بيشير لها
      // بنفس منطق الموبايل (NotificationRouter) بس بمسار سطح المكتب.
      onTapItem: (item) async {
        final id = item.id;
        if (id.isNotEmpty) {
          try {
            await DesktopActionsService.instance.markNotificationsRead(ids: [id]);
          } catch (_) {
            // التحديد مش شرط للفتح.
          }
        }
        final route = desktopRouteForNotification(item.raw);
        if (!context.mounted) return;
        if (route == null || route.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('الإشعار مالوش شاشة مخصصة — التفاصيل متاحة على الموقع.')),
          );
          return;
        }
        context.push(route);
      },
    );
  }
}

class DesktopFavoritesScreen extends StatelessWidget {
  const DesktopFavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DesktopList(
      keyPrefix: 'desktop-favorites',
      title: 'المفضلة',
      emptyText: 'مفيش كورسات في المفضلة.',
      onTapItem: (item) => context.push('/desktop-course/${item.id}'),
      load: () async {
        final data = await DesktopApiService().feed(section: 'favorites');
        return _items(data['favorites']);
      },
    );
  }
}

List<DesktopItem> _items(dynamic raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map(DesktopItem.fromMap).toList();
}

/// شهاداتي: نفس دالة getMyCertificates اللي بيستخدمها الموبايل.
class DesktopCertificatesScreen extends StatefulWidget {
  const DesktopCertificatesScreen({super.key});

  @override
  State<DesktopCertificatesScreen> createState() => _DesktopCertificatesScreenState();
}

class _DesktopCertificatesScreenState extends State<DesktopCertificatesScreen> {
  final _api = DesktopApiService();
  List<Map<String, dynamic>> _items = const [];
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
      final data = await _api.myCertificates();
      final list = (data['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الشهادات: $e';
        _loading = false;
      });
    }
  }

  /// W-43: يحفظ الشهادة PDF في مجلد التنزيلات (ويندوز: Downloads).
  Future<void> _savePdf(Map<String, dynamic> raw) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final cert = Certificate.fromMap(raw);
      final file = await CertificateService.instance.buildPdf(cert);
      Directory? dir;
      try {
        dir = await getDownloadsDirectory();
      } catch (_) {}
      dir ??= await getApplicationDocumentsDirectory();
      final out = File('${dir.path}${Platform.pathSeparator}fahemt-certificate-${cert.certNo}.pdf');
      await file.copy(out.path);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('اتحفظ في: ${out.path}')));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('تعذّر تحميل الشهادة: $e')));
    }
  }

  Future<void> _share(Map<String, dynamic> raw) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await CertificateService.instance.sharePdf(Certificate.fromMap(raw));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('تعذّرت المشاركة: $e')));
    }
  }

  String _date(dynamic ms) {
    final v = ms is num ? ms.toInt() : 0;
    if (v <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(v);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('شهاداتي'),
        centerTitle: true,
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
          }
          if (_items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('مفيش شهادات لسه. الشهادة بتتصدر بعد ما تخلص متطلبات الكورس.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: _items.map((c) {
              final title = (c['courseTitle'] ?? c['title'] ?? '').toString();
              final no = (c['certificationId'] ?? c['certNo'] ?? '').toString();
              final issued = _date(c['issuedAtMs']);
              return Card(
                key: ValueKey('desktop-cert-$no'),
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: ListTile(
                  leading: const Icon(Icons.workspace_premium, color: AppColors.primaryDark, size: 32),
                  title: Text(title.isEmpty ? 'شهادة' : title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text([if (no.isNotEmpty) no, if (issued.isNotEmpty) issued].join(' · ')),
                  // W-43: تحميل PDF + مشاركة + تحقق.
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      key: ValueKey('desktop-cert-pdf-$no'),
                      tooltip: 'تحميل PDF',
                      onPressed: () => _savePdf(c),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                    ),
                    IconButton(
                      key: ValueKey('desktop-cert-share-$no'),
                      tooltip: 'مشاركة',
                      onPressed: () => _share(c),
                      icon: const Icon(Icons.share_outlined),
                    ),
                    IconButton(
                      key: ValueKey('desktop-cert-verify-$no'),
                      tooltip: 'افتح للتحقق',
                      onPressed: () {
                        final code = no.isNotEmpty ? no : (c['verifyCode'] ?? '').toString();
                        if (code.isEmpty) return;
                        launchUrl(Uri.parse('https://www.fahemt.online/verify/${Uri.encodeComponent(code)}'),
                            mode: LaunchMode.externalApplication);
                      },
                      icon: const Icon(Icons.verified_outlined),
                    ),
                  ]),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }
}

/// حسابي: بيانات الحساب من desktopBootstrap + تسجيل الخروج + روابط سريعة.
class DesktopAccountScreen extends StatefulWidget {
  const DesktopAccountScreen({super.key});

  @override
  State<DesktopAccountScreen> createState() => _DesktopAccountScreenState();
}

class _DesktopAccountScreenState extends State<DesktopAccountScreen> {
  final _api = DesktopApiService();
  Map<String, dynamic> _profile = const {};
  bool _loading = true;
  String? _error;
  bool _signingOut = false;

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
      final data = await _api.bootstrap(await _api.token());
      final profile = (data['profile'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل بيانات الحساب: $e';
        _loading = false;
      });
    }
  }

  /// W-03: الخروج لازم يتأكد إن ملف الجلسة اتمسح فعلاً. لو الحذف فشل
  /// (الملف مقفول/صلاحية ناقصة) منخرجش كذب — بنقول للمستخدم يقفل التطبيق.
  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    var ok = await RestAuthService().signOut();
    if (!ok) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      ok = await RestAuthService().signOut();
    }
    if (!ok) {
      if (mounted) {
        setState(() => _signingOut = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('مقدرناش نمسح الجلسة، اقفل التطبيق وافتحه وجرّب تاني'),
            duration: Duration(seconds: 5),
          ),
        );
      }
      return;
    }
    AuthState.markSignedOut();
    AuthState.role.value = '';
    ViewerIdentity.clear();
    if (mounted) {
      setState(() => _signingOut = false);
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي'), centerTitle: true),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
                ]),
              ),
            );
          }
          final name = (_profile['fullName'] ?? '').toString();
          final email = (_profile['email'] ?? '').toString();
          final phone = (_profile['phone'] ?? '').toString();
          final publicId = (_profile['publicId'] ?? '').toString();
          final verified = _profile['verified'] == true;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(children: [
                CircleAvatar(radius: 30, backgroundColor: AppColors.emeraldLight, child: Text(
                  name.isNotEmpty ? name.substring(0, 1) : '؟',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                )),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name.isEmpty ? 'بدون اسم' : name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                    if (email.isNotEmpty) Text(email, style: const TextStyle(color: AppColors.muted)),
                  ]),
                ),
              ]),
              const SizedBox(height: 18),
              _row('رقم الحساب', publicId.isEmpty ? '—' : publicId),
              _row('الموبايل', phone.isEmpty ? '—' : phone),
              _row('الحساب موثّق', verified ? 'أيوه' : 'لسه'),
              const SizedBox(height: 20),
              const DesktopRoleSwitch(),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.lock_outline, color: AppColors.primaryDark),
                title: const Text('تغيير كلمة السر'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-change-password'),
              ),
              ListTile(
                leading: const Icon(Icons.no_accounts_outlined, color: AppColors.primaryDark),
                title: const Text('حذف الحساب'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-delete-account'),
              ),
              ListTile(
                leading: const Icon(Icons.support_agent, color: AppColors.primaryDark),
                title: const Text('الدعم'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-support'),
              ),
              // DSK-13: سجل عمليات الدفع + عمليات السحب.
              ListTile(
                key: const ValueKey('desktop-account-payments-link'),
                leading: const Icon(Icons.receipt_long_outlined, color: AppColors.primaryDark),
                title: const Text('مدفوعاتي'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-account-payments'),
              ),
              ListTile(
                key: const ValueKey('desktop-account-withdrawals-link'),
                leading: const Icon(Icons.account_balance_outlined, color: AppColors.primaryDark),
                title: const Text('مستحقاتي'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-account-withdrawals'),
              ),
              ListTile(
                leading: const Icon(Icons.workspace_premium, color: AppColors.primaryDark),
                title: const Text('شهاداتي'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-certificates'),
              ),
              ListTile(
                leading: const Icon(Icons.favorite_border, color: AppColors.primaryDark),
                title: const Text('المفضلة'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-favorites'),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_none, color: AppColors.primaryDark),
                title: const Text('الإشعارات'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => context.push('/desktop-notifications'),
              ),
              const Divider(height: 28),
              OutlinedButton.icon(
                key: const ValueKey('desktop-signout'),
                onPressed: _signingOut ? null : _signOut,
                icon: const Icon(Icons.logout),
                label: Text(_signingOut ? 'جارٍ الخروج...' : 'تسجيل الخروج'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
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
