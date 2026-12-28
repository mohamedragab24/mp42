import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform, exit;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:phone_input/phone_input_package.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_router.dart';
import 'desktop/desktop_layout.dart';
import 'package:fahmani/desktop/forced_surface.dart';
import 'hub/hub_common.dart';
import 'theme/app_theme.dart';
import 'services/deep_link_service.dart';
import 'services/screen_protection_service.dart';
import 'update/windows_updater.dart';
import 'widgets/update_gate.dart';
import 'widgets/mini_player_bar.dart';
import 'services/notification_service.dart';
import 'services/notification_router.dart';
import 'services/pending_route.dart';
import 'services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/api_functions.dart';
import 'services/firebase_bootstrap.dart';
import 'services/error_center.dart';
import 'services/storage_janitor.dart';
import 'services/verification_gate.dart';
import 'services/admin_view_mode.dart';
import 'services/rest_auth_service.dart';
import 'services/auth_state.dart';
import 'services/desktop_api_service.dart';
import 'package:path_provider/path_provider.dart';


/// W-21: إغلاق تسجيل جلسة اتقفل التطبيق قبل ما يبعته.
Future<void> _flushPendingRecordingEnd() async {
  try {
    final sp = await SharedPreferences.getInstance();
    final rid = sp.getString('pending_end_recording') ?? '';
    if (rid.isEmpty) return;
    try {
      await HttpsCallable('endIstifhamRecording').call<Map<String, dynamic>>({'requestId': rid}).timeout(const Duration(seconds: 6));
      await sp.remove('pending_end_recording');
    } catch (_) {
      // لسه الشبكة مش جاهزة: نحاول تاني في الفتح الجاي.
    }
  } catch (_) {}
}

/// يمسح مجلد نسخ PDF المؤقتة القديمة عند بدء التشغيل (W-14).
Future<void> _cleanupPdfTemp() async {
  try {
    final base = await getTemporaryDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}fahemt-pdf');
    if (await d.exists()) await d.delete(recursive: true);
  } catch (_) {}
}

Future<void> main() async {
  // مشغل الفيديو على ويندوز (media_kit) لازم يتهيّأ قبل أي Player.
  if (Platform.isWindows) {
    MediaKit.ensureInitialized();
    // مثبتات التحديث المؤقتة تتمسح عند الفتح (بعد ما التحديث يتثبت).
    unawaited(WindowsUpdateDownloader.cleanupStale());
  }
  // W-14: أي نسخة PDF قديمة من فتحة سابقة (قفل بالقوة/انهيار) تتمسح عند الإقلاع.
  unawaited(_cleanupPdfTemp());
  // W-21: لو التطبيق اتقفل أثناء جلسة، بنبعت إغلاق التسجيل المعلّق أول ما يفتح.
  unawaited(_flushPendingRecordingEnd());
  // وضع التشخيص الآلي لتسجيل الدخول على ويندوز (طلب محمد ٢٣ ديسمبر):
  // يتفعّل بـ--self-test-login أو FAHEMT_SELF_TEST_LOGIN=1، بياخد الإيميل والباسورد
  // من متغيرات البيئة، وبيشغّل نفس مسار الدخول الحقيقي (RestAuthService ثم
  // desktopBootstrap) ويطبع سطر نتيجة واحد. الباسورد مابيتطبعش أبدًا.
  if (await _runLoginSelfTestIfRequested()) return;

  // كل خطأ غير ملتقط (Flutter / async / zone) يظهر فورًا في بطاقة حمراء بسببه والمطلوب لحله.
  await runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    ErrorCenter.instance.install();
    // بوابة التحقق: أي خدمة بتتوقف لأن الرقم/الهوية مش موثقين توجّه المستخدم للتوثيق.
    VerificationGate.install();
    // الإشعارات بتتكتب من السيرفر بس؛ التطبيق بيقرأها ويعرضها ومبيكتبهاش.
    // حالة الاتصال معروفة قبل أول شاشة: بدون إنترنت يفتح التطبيق على وضع الأوفلاين.
    await ConnectivityService.instance.init();
    // وضع رؤية حساب الإدارة (لو محفوظ من آخر مرة).
    await AdminViewModeService.instance.load();
    // ويندوز: حالة الدخول من جلسة REST المحفوظة (FirebaseAuth مالوش تنفيذ هناك).
    await AuthState.initWindows();

    // The UI must never wait for Firebase. Start the Firebase connection in
    // the background and let the app open immediately.
    runApp(const MasarApp());
    unawaited(FirebaseBootstrap.instance.start());
  }, (error, stack) {
    ErrorCenter.instance.report(error, stack: stack, where: 'خطأ غير متوقع');
  });
}


/// تشخيص تسجيل الدخول لسطح المكتب: بيرجّع true لو اشتغل (والتطبيق يقفل بعدها).
///
/// السطر اللي بيطلع في stdout واحد من اتنين، والـCI بيعتمد عليه:
///   SELFTEST_LOGIN_OK uid=<uid> courses=<n>
///   SELFTEST_LOGIN_FAIL code=<code> message=<نص عربي مختصر>
/// مفيش أي باسورد ولا توكن في المخرجات.
Future<bool> _runLoginSelfTestIfRequested() async {
  // بيتفعّل بمتغير بيئة (الـCI بيحطه) أو بوسيط سطر أوامر --self-test-login.
  final envFlag = Platform.environment['FAHEMT_SELF_TEST_LOGIN'] == '1';
  final hasArg = Platform.executableArguments.any((a) => a.contains('self-test-login'));
  if (!envFlag && !hasArg) return false;
  // path_provider (تخزين الجلسة) محتاج الـbinding مهيّأ قبل أي قناة منصة.
  WidgetsFlutterBinding.ensureInitialized();

  void out(String line) {
    // ignore: avoid_print
    print(line);
  }

  try {
    final email = Platform.environment['FAHEMT_TEST_EMAIL'] ?? '';
    final password = Platform.environment['FAHEMT_TEST_PASSWORD'] ?? '';
    if (email.isEmpty || password.isEmpty) {
      out('SELFTEST_LOGIN_FAIL code=missing-env message=FAHEMT_TEST_EMAIL/PASSWORD غير موجودين');
      exit(1);
    }
    final session = await RestAuthService().signIn(email, password);
    final data = await DesktopApiService().bootstrap(session.idToken);
    // نفس ترتيب الدخول الحقيقي (W-05): الحفظ بعد نجاح التحقق من السيرفر.
    await RestAuthService().persist();
    final courses = (data['courses'] as List?)?.length ?? 0;
    out('SELFTEST_LOGIN_OK uid=${session.uid} courses=$courses');

    // فحص تشفير ملف الجلسة (بدون أي أسرار): الشكل الجديد لازم يكون dpapi.
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}fahemt_session.json');
      final raw = await f.readAsString();
      final env = jsonDecode(raw);
      final enc = env is Map ? (env['enc'] ?? 'none') : 'none';
      final ver = env is Map ? (env['v'] ?? 0) : 0;
      final hasPlain = raw.contains('refreshToken');
      out('SELFTEST_SESSION_FILE enc=$enc v=$ver plaintext=$hasPlain bytes=${raw.length}');
    } catch (e) {
      out('SELFTEST_SESSION_FILE read-failed=$e');
    }

    // خروج + تأكيد إن الملف اتمسح (طلب محمد: زرار الخروج على ويندوز).
    if (Platform.environment['FAHEMT_SELF_TEST_LOGOUT'] == '1') {
      final gone = await RestAuthService().signOut();
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}fahemt_session.json');
      final stillThere = await f.exists();
      if (gone && !stillThere) {
        out('SELFTEST_LOGOUT_OK file=deleted');
      } else {
        out('SELFTEST_LOGOUT_FAIL file_exists=$stillThere signOut=$gone');
        exit(1);
      }
    }
    exit(0);
  } on RestAuthException catch (e) {
    out('SELFTEST_LOGIN_FAIL code=${e.code} message=${e.messageAr}');
    exit(1);
  } on DesktopApiException catch (e) {
    out('SELFTEST_LOGIN_FAIL code=bootstrap-failed message=${e.message}');
    exit(1);
  } catch (e) {
    out('SELFTEST_LOGIN_FAIL code=unexpected message=$e');
    exit(1);
  }
  // ignore: dead_code
  return true;
}

class MasarApp extends StatefulWidget {
  const MasarApp({super.key});

  @override
  State<MasarApp> createState() => _MasarAppState();
}

class _MasarAppState extends State<MasarApp> {
  late final router = buildRouter();
  final deepLinkService = DeepLinkService();
  final screenProtection = ScreenProtectionService();
  bool _blockContent = false;

  @override
  void initState() {
    super.initState();
    // Keep startup lightweight: optional services are initialized after the
    // first frame and each failure is isolated so one plugin can never stop
    // the main application from opening.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try { deepLinkService.init(router); } catch (_) {}
      screenProtection.init().catchError((_) {});
      // صيانة التخزين: حذف APK التحديثات القديمة وسقف الكاش وتنظيف التسجيلات العالقة — لا تؤخر الإقلاع
      StorageJanitor.run().catchError((_) {});
      // Firebase Messaging must not be touched until the Firebase bootstrap
      // controller reports that native Firebase is ready.
      _initMessagingSafely();
    });
    screenProtection.shouldBlockContent.listen((block) {
      if (mounted) setState(() => _blockContent = block);
    });
    // فشل تشغيل Firebase يظهر فورًا بسببه (بدل أن يبقى التطبيق بلا بيانات بصمت)
    FirebaseBootstrap.instance.error.addListener(_onBootstrapError);
  }

  void _onBootstrapError() {
    final msg = FirebaseBootstrap.instance.error.value;
    if (msg == null || msg.isEmpty) return;
    ErrorCenter.instance.report(StateError(msg), where: 'تشغيل Firebase');
  }

  Future<void> _initMessagingSafely() async {
    // W-39: ويندوز مالوش FirebaseMessaging، فبنشغّل خدمة الإشعارات (فحص
    // desktopFeed + toast ويندوز) من غير ما نستنى Firebase ولا نلمس الـpush.
    if (Platform.isWindows) {
      try {
        await NotificationService().init(router: router);
      } catch (_) {}
      return;
    }
    try {
      // A-03: بنستنى إشارة الجاهزية نفسها (مش ٥ ثواني عدّ) بمهلة ٦٠ ثانية،
      // عشان الأجهزة البطيئة/الشبكة الضعيفة تلحق تهيّئ الإشعارات.
      if (!FirebaseBootstrap.instance.ready.value) {
        try {
          await FirebaseBootstrap.instance.waitUntilReady(timeout: const Duration(seconds: 60));
        } catch (_) {
          ErrorCenter.instance.report(
            StateError('الإشعارات اتأخرت في التهيئة (Firebase مش جاهز)'),
            where: 'تهيئة الإشعارات',
          );
          return;
        }
      }
      if (!mounted) return;

      try {
        await NotificationService().init(router: router);
      } catch (_) {}

      // الضغط على الإشعار يفتح الشاشة المعنيّة بالضبط (ديب لينك من بيانات الإشعار)
      try {
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          if (!mounted) return;
          final route = NotificationRouter.routeFor(message.data);
          if (route == null || route.isEmpty) return;
          // مسجّل؟ نفتح الوجهة فورًا. مش مسجّل؟ نحفظها وتُفتح بعد الدخول.
          if (FirebaseAuth.instance.currentUser == null) {
            PendingRoute.set(route);
            return;
          }
          if (NotificationRouter.isWebPath(route)) {
            openWebPage(context, route);
            return;
          }
          router.push(route);
        });
      } catch (_) {}

      try {
        final message = await FirebaseMessaging.instance.getInitialMessage();
        if (!mounted || message == null) return;
        final route = NotificationRouter.routeFor(message.data);
        if (route == null || route.isEmpty) return;
        if (FirebaseAuth.instance.currentUser == null) {
          PendingRoute.set(route);
          return;
        }
        if (NotificationRouter.isWebPath(route)) {
          await openWebPage(context, route);
          return;
        }
        router.push(route);
      } catch (_) {}
    } catch (_) {
      // Messaging is optional during startup. It must never blank the app.
    }
  }

  @override
  void dispose() {
    FirebaseBootstrap.instance.error.removeListener(_onBootstrapError);
    deepLinkService.dispose();
    screenProtection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'فهمت',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
      locale: const Locale('ar'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        PhoneFieldLocalization.delegate,
      ],
      supportedLocales: const [Locale('ar'), Locale('en')],
      builder: (context, child) {
        // Force RTL app-wide regardless of device locale, matching the
        // brand's primary language. وعلى سطح المكتب بنكبّر الخطوط بمقياس
        // محسوب من عرض الشاشة (طلب محمد: الخط صغير على الكمبيوتر).
        return ForcedSurface(
          child: DesktopTextScale(
          child: Directionality(
          textDirection: TextDirection.rtl,
          child: Stack(
            children: [
              UpdateGate(child: SafeArea(top: false, left: false, right: false, child: child ?? const SizedBox())),
              // المشغل المصغّر: يستمر فوق كل الشاشات بعد تصغير شاشة الدرس
              const Positioned(left: 0, right: 0, bottom: 0, child: MiniPlayerBar()),
              // iOS-only in practice (Android never sets _blockContent since
              // FLAG_SECURE already blocks capture at the OS level). Covers
              // every screen — not just the player — the instant a
              // recording starts or a screenshot is taken.
              if (_blockContent)
                Container(
                  color: AppColors.primaryDark,
                  alignment: Alignment.center,
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline, color: AppColors.gold, size: 34),
                      SizedBox(height: 12),
                      Text('تم إخفاء المحتوى لحمايته',
                          style: TextStyle(color: AppColors.paper, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              // بطاقات الأخطاء: تظهر فوق أي شاشة بسبب الخطأ والمطلوب لحله
              const ErrorOverlay(),
            ],
          ),
          ),
          ),
        );
      },
    );
  }
}
