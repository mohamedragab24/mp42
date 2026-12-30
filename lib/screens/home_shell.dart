import 'dart:io' show Platform;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/notification_service.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../services/desktop_api_service.dart';
import '../services/device_lock_service.dart';
import '../services/admin_view_mode.dart';
import '../services/api_functions.dart';

import 'hub_tabs.dart';
import 'desktop/desktop_tabs.dart';
import 'groups_tab.dart';
import '../theme/app_theme.dart';
import '../hub/app_drawer.dart';
import '../hub/hub_common.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  int _refreshNonce = 0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // ب-٨: أي نداء من حساب مقفول بيرجّع account-locked → شاشة القفل على طول.
    DesktopApiService.onAccountLocked = () {
      if (mounted) context.go('/account-locked');
    };
    _syncRole();
    _checkAccountLock();
    _checkDeviceLock();
    DeviceLockService.lockedSignal.addListener(_onDeviceMismatch);
    // A-01: فحص دوري لقفل الجهاز كل ١٠ دقايق.
    _deviceTimer = Timer.periodic(const Duration(minutes: 10), (_) => _checkDeviceLock());
  }

  Timer? _deviceTimer;

  /// بند 5.4: السيرفر رفض الطلب بـdevice-mismatch → شاشة حجب الجهاز فورًا.
  void _onDeviceMismatch() {
    if (!mounted) return;
    DeviceLockService.lockedSignal.value = false;
    context.go('/device-locked');
  }

  @override
  void dispose() {
    DeviceLockService.lockedSignal.removeListener(_onDeviceMismatch);
    _deviceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// الرتبة مصدرها السيرفر: بنقراها عند الدخول وكل مرة التطبيق يرجع من الخلفية،
  /// عشان أي تبديل من المنصة يظهر هنا فورًا.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _syncRole();
    // A-01/A-04: مع كل رجوع للتطبيق نعيد فحص الجهاز وحالة الحساب.
    _checkDeviceLock();
    _checkAccountLock();
    // A-02: لو توكن الإشعارات مااتكتبش (شبكة وقت الدخول) بنحاول تاني هنا.
    NotificationService().retryPendingToken();
  }

  Future<void> _syncRole() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await refreshWebRole(uid);
  }

  /// حساب عليه طلب حذف: السيرفر بيرفض كل الدوال، فنعرض شاشة القفل وزر إلغاء الطلب بس.
  Future<void> _checkAccountLock() async {
    // سطح المكتب مالوش Firebase، فالحالة بتيجي من getDeletionStatus مباشرة (ب-٥/ب-٨).
    if (Platform.isWindows) {
      try {
        final st = (await DesktopApiService().accountStatus())['status']?.toString() ?? 'none';
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.setString('deletion_status', st);
        } catch (_) {}
        if ((st == 'pending' || st == 'blocked') && mounted) context.go('/account-locked');
      } catch (_) {
        try {
          final sp = await SharedPreferences.getInstance();
          final cached = sp.getString('deletion_status') ?? '';
          if ((cached == 'pending' || cached == 'blocked') && mounted) context.go('/account-locked');
        } catch (_) {}
      }
      return;
    }
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getDeletionStatus')
          .call<Map<String, dynamic>>({});
      final st = (r.data['status'] ?? 'none').toString();
      try {
        final sp = await SharedPreferences.getInstance();
        // ب-٤١: بعد الإلغاء أو التنفيذ بنمسح الحالة عشان مايفضلش يحوّل على شاشة القفل
        if (st == 'pending' || st == 'blocked') {
          await sp.setString('deletion_status', st);
        } else {
          await sp.remove('deletion_status');
        }
      } catch (_) {}
      if ((st == 'pending' || st == 'blocked') && mounted) context.go('/account-locked');
    } catch (_) {
      // A-04: النداء فشل → بنستخدم آخر حالة معروفة بدل ما نفترض إن الحساب سليم.
      try {
        final sp = await SharedPreferences.getInstance();
        final cached = sp.getString('deletion_status') ?? '';
        if ((cached == 'pending' || cached == 'blocked') && mounted) context.go('/account-locked');
      } catch (_) {}
    }
  }

  /// جلسة محفوظة على جهاز غير الجهاز المسجّل: شاشة طلب اعتماد الجهاز.
  Future<void> _checkDeviceLock() async {
    final lock = await DeviceLockService.claim();
    if (!lock.locked || !mounted) return;
    context.go('/device-locked');
  }

  // سطح المكتب مالهوش Firestore، فالتابات بتقرا من دوال السيرفر (desktopFeed)
  // بدل الشاشات المبنية على FirebaseAuth/Firestore.
  final List<Widget> _tabs = Platform.isWindows
      ? const [
          DesktopCoursesTab(),
          DesktopGroupsTab(),
          DesktopIstifhamsTab(),
          DesktopMufhemsTab(),
        ]
      : const [
          CoursesHubTab(),
          GroupsTab(),
          IstifhamatHubTab(),
          MufhemsHubTab(),
        ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isWindows) return;
    // الشريط الجانبي في الشاشات الفرعية بينادي /home?tab=N
    final tab = GoRouterState.of(context).uri.queryParameters['tab'];
    final i = int.tryParse(tab ?? '');
    if (i != null && i >= 0 && i < _tabs.length && i != _index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _index = i);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // سطح المكتب: شريط تنقل ثابت على الجنب (مش درج مخفي ولا شريط سفلي).
    if (Platform.isWindows) {
      return _buildDesktopShell(context);
    }
    return Scaffold(
      key: _scaffoldKey,
      drawer: const AppDrawer(),
      body: AnimatedBuilder(
        animation: AdminViewModeService.instance,
        builder: (context, _) {
          final vm = AdminViewModeService.instance;
          final tabs = IndexedStack(
            index: _index,
            children: _tabs.map((tab) => KeyedSubtree(
              key: ValueKey('$_refreshNonce-${tab.runtimeType}'),
              child: tab,
            )).toList(),
          );
          if (!vm.isActive) return tabs;
          return Column(children: [
            _AdminViewBanner(mode: vm),
            Expanded(child: tabs),
          ]);
        },
      ),
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'support-fab',
        tooltip: 'خدمة العملاء',
        onPressed: () => context.push('/support-chat'),
        child: const Icon(Icons.support_agent, size: 20),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) {
          // آخر زر "المزيد" يفتح القائمة الجانبية بدون تغيير التبويب
          if (index == _tabs.length) {
            _scaffoldKey.currentState?.openDrawer();
            return;
          }
          setState(() => _index = index);
        },
        backgroundColor: AppColors.white,
        indicatorColor: AppColors.emeraldLight,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: 'الكورسات'),
          NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'المجموعات'),
          NavigationDestination(icon: Icon(Icons.help_outline), selectedIcon: Icon(Icons.help), label: 'الاستفهامات'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'المفهمين'),
          NavigationDestination(icon: Icon(Icons.menu), selectedIcon: Icon(Icons.menu_open), label: 'المزيد'),
        ],
      ),
    );
  }

  /// هيكل سطح المكتب: شريط تنقل ثابت على الجنب + المحتوى.
  Widget _buildDesktopShell(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final extended = width >= 1500;
    final tabs = IndexedStack(
      index: _index,
      children: _tabs
          .map((tab) => KeyedSubtree(key: ValueKey('$_refreshNonce-${tab.runtimeType}'), child: tab))
          .toList(),
    );
    return Scaffold(
      key: _scaffoldKey,
      drawer: const AppDrawer(),
      body: Row(
        children: [
          NavigationRail(
            key: const ValueKey('desktop-rail'),
            extended: extended,
            minExtendedWidth: 220,
            minWidth: 92,
            // اسم القسم تحت الأيقونة في كل الأوضاع + مسافة بين الأقسام (طلب محمد).
            labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            groupAlignment: -0.9,
            selectedIndex: _index,
            onDestinationSelected: (index) {
              if (index == _tabs.length) {
                _scaffoldKey.currentState?.openDrawer();
                return;
              }
              setState(() {
                _index = index;
                // W-54: رجوع التاب للتركيز = تحميل جديد فورًا بدل القايمة القديمة.
                _refreshNonce++;
              });
            },
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: extended
                  ? const Text('فهمت', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: AppColors.primaryDark))
                  : const Icon(Icons.school, color: AppColors.primaryDark),
            ),
            destinations: const [
              NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: Text('الكورسات')),
              NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: Text('المجموعات')),
              NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.help_outline), selectedIcon: Icon(Icons.help), label: Text('الاستفهامات')),
              NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: Text('المفهمين')),
              NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.menu), label: Text('المزيد')),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: tabs),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'support-fab',
        tooltip: 'خدمة العملاء',
        onPressed: () => context.push('/desktop-support'),
        child: const Icon(Icons.support_agent, size: 20),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
    );
  }
}

/// شريط ثابت أعلى الشاشة في وضع رؤية حساب الإدارة: يوضح الوضع، وفيه طريق رجوع للوحة التحكم.
class _AdminViewBanner extends StatelessWidget {
  final AdminViewModeService mode;
  const _AdminViewBanner({required this.mode});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryDark,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8),
          child: Row(children: [
            const Icon(Icons.visibility_outlined, size: 18, color: AppColors.paper),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'وضع الرؤية: ${mode.label} — التصفح فقط بدون تنفيذ',
                style: const TextStyle(color: AppColors.paper, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.paper, padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: () async {
                await AdminViewModeService.instance.clear();
                if (context.mounted) context.go('/admin-control');
              },
              child: const Text('رجوع للوحة التحكم', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
  }
}
