// جولة فحص كاملة على نسخة ويندوز (طلب محمد: «جربو بقا وخليه مفهوش أي مشاكل»).
// بيدخل بحساب الاختبار، وبيلف على كل شاشة من شاشات الموبايل اللي بتظهر في التطبيق،
// وبيسجّل لكل واحدة: فتحت ولا لأ، النصوص اللي ظهرت، عدد العناصر، وصورة PNG.
// النتيجة بتتكتب في ui-walk-report.json وبتترفع مع البيلد.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import 'package:fahmani/desktop/forced_surface.dart';
import 'package:fahmani/services/desktop_actions_service.dart';
import 'package:fahmani/services/desktop_api_service.dart';
import 'package:fahmani/services/desktop_routes.dart';
import 'package:fahmani/main.dart' as app;

/// الشاشات اللي بنلف عليها: (المسار، اسم للصورة، هل متوقع بيانات؟)
const List<List<String>> kRoutes = [
  ['/home', 'home', 'yes'],
  ['/desktop-account', 'desktop-account', 'yes'],
  ['/desktop-notifications', 'desktop-notifications', 'yes'],
  ['/desktop-favorites', 'desktop-favorites', 'no'],
  ['/desktop-certificates', 'desktop-certificates', 'no'],
  ['/desktop-course/desktop-test-course', 'desktop-course', 'yes'],
  ['/desktop-lesson/desktop-test-course/lesson-test-1', 'desktop-lesson', 'yes'],
  ['/account', 'account', 'yes'],
  ['/groups', 'groups', 'yes'],
  ['/group/desktop-test-group', 'group-detail', 'yes'],
  ['/favorites', 'favorites', 'no'],
  ['/downloads', 'downloads', 'no'],
  ['/certificates', 'certificates', 'no'],
  ['/notifications', 'notifications', 'yes'],
  ['/portfolio', 'portfolio', 'yes'],
  ['/portfolio/mine', 'portfolio-mine', 'yes'],
  ['/mufhems', 'mufhems', 'yes'],
  ['/requests/browse', 'requests-browse', 'yes'],
  ['/requests/mine', 'requests-mine', 'yes'],
  ['/offers/mine', 'offers-mine', 'yes'],
  ['/course/desktop-test-course', 'course-detail', 'yes'],
  ['/account-security', 'account-security', 'yes'],
  ['/change-password', 'change-password', 'yes'],
  ['/delete-account', 'delete-account', 'yes'],
  ['/identity-verification', 'identity-verification', 'yes'],
  ['/verify-phone', 'verify-phone', 'yes'],
  ['/support-chat', 'support-chat', 'yes'],
  ['/admin', 'admin', 'no'],
  ['/desktop-groups', 'desktop-groups', 'yes'],
  ['/desktop-istifhams', 'desktop-istifhams', 'yes'],
  ['/desktop-mufhems', 'desktop-mufhems', 'yes'],
  ['/desktop-portfolio', 'desktop-portfolio', 'yes'],
  ['/desktop-my-works', 'desktop-my-works', 'yes'],
  ['/desktop-offers', 'desktop-offers', 'no'],
  ['/desktop-browse-requests', 'desktop-browse', 'no'],
  ['/desktop-downloads', 'desktop-downloads', 'no'],
  ['/desktop-group/desktop-test-group', 'desktop-group', 'yes'],
  ['/desktop-istifham/desktop-test-istifham', 'desktop-istifham', 'yes'],
  ['/desktop-change-password', 'desktop-change-password', 'yes'],
  ['/desktop-delete-account', 'desktop-delete-account', 'yes'],
  ['/desktop-support', 'desktop-support', 'yes'],
  ['/desktop-messages', 'desktop-messages', 'no'],
];

/// تصوير بمقاس محدد (بيستخدمه إثبات المقاسات).
Future<String> _captureAt(WidgetTester tester, String path, Size size) async {
  try {
    final views = tester.binding.renderViews;
    if (views.isEmpty) return 'no-view';
    final layer = views.first.debugLayer;
    if (layer is! OffsetLayer) return 'no-layer';
    // بنصوّر منطقة السطح الإجباري بالظبط (المقاس بعد التصغير) بـpixelRatio
    // عالي، فالصورة تطلع بمقاس الشاشة المطلوب بالكامل من غير فراغ.
    var rect = Offset.zero & views.first.size;
    var ratio = 1.0;
    final box = forcedSurfaceKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final m = box.getTransformTo(null);
      final sc = m.getMaxScaleOnAxis();
      final tl = MatrixUtils.transformPoint(m, Offset.zero);
      rect = Rect.fromLTWH(tl.dx, tl.dy, box.size.width * sc, box.size.height * sc);
      ratio = 1 / sc;
    }
    final image = await layer.toImage(rect, pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return 'no-bytes';
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
    return '${image.width}x${image.height}';
  } catch (e) {
    return 'err:$e';
  }
}

Future<String> _capture(WidgetTester tester, String path) async {
  try {
    final views = tester.binding.renderViews;
    if (views.isEmpty) return 'no-view';
    final view = views.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) return 'no-layer';
    final image = await layer.toImage(Offset.zero & view.size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return 'no-bytes';
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
    return '${image.width}x${image.height}';
  } catch (e) {
    return 'err:$e';
  }
}

List<String> _texts({int max = 12}) {
  final out = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final d = (e.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) out.add(d.trim());
    if (out.length >= max) break;
  }
  return out;
}

int _cards() {
  var n = find.byType(Card).evaluate().length;
  n += find.byType(ListTile).evaluate().length;
  return n;
}

const _badMarkers = [
  'يجب تسجيل الدخول أولاً',
  'تعذّر',
  'تعذر',
  'حدث خطأ',
  'خطأ غير متوقع',
  'Unhandled',
  'Exception',
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final originalErrorWidgetBuilder = ErrorWidget.builder;

  testWidgets('جولة كل الشاشات على ويندوز', (tester) async {
    final email = Platform.environment['FAHEMT_TEST_EMAIL'] ?? '';
    final password = Platform.environment['FAHEMT_TEST_PASSWORD'] ?? '';
    if (email.isEmpty || password.isEmpty) {
      print('WALK_FAIL code=missing-env');
      fail('FAHEMT_TEST_EMAIL / FAHEMT_TEST_PASSWORD غير موجودين');
    }

    app.main();

    final emailField = find.byKey(const Key('login_email'));
    // الشاشة الرئيسية على ويندوز بقت NavigationRail (مش NavigationBar).
    bool shellReady() =>
        find.byType(NavigationRail).evaluate().isNotEmpty || find.byType(NavigationBar).evaluate().isNotEmpty;
    // ممكن التطبيق يفتح داخل الجلسة المحفوظة (الاختبار اللي قبله سجّل دخول).
    for (var i = 0; i < 60 && emailField.evaluate().isEmpty && !shellReady(); i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    // W-37: مكافئ FLAG_SECURE على ويندوز — بيتأكد قبل الدخول عشان يشتغل
    // حتى لو حساب الاختبار نفسه فشل.
    try {
      const protect = MethodChannel('fahemt/screen_protection');
      final enabled = await protect.invokeMethod<bool>('enable');
      print('SCREEN_PROTECT_OK=${enabled == true}');
    } catch (e) {
      print('SCREEN_PROTECT_FAIL=$e');
    }

    if (emailField.evaluate().isNotEmpty) {
      await tester.enterText(emailField, email);
      await tester.enterText(find.byKey(const Key('login_password')), password);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('login_submit')));
      for (var i = 0; i < 80 && emailField.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pump(const Duration(seconds: 1));
      if (emailField.evaluate().isNotEmpty) {
        print('WALK_FAIL code=login');
        await _capture(tester, 'walk-login-failed.png');
        fail('الدخول فشل');
      }
      print('WALK_LOGIN_OK');
    } else if (shellReady()) {
      print('WALK_ALREADY_SIGNED_IN');
    } else {
      await _capture(tester, 'walk-no-screen.png');
      fail('مفيش شاشة دخول ولا شاشة رئيسية');
    }

    // فلترة التصنيفات الجديدة: نداء حقيقي بـcategoryGroupId/categoryOptionId.
    // بنقارن عدد العناصر مع النداء غير المفلتر — لو السيرفر بيرمي البارامترات
    // الأرقام هتطلع زي بعضها بالظبط وده اللي بنكشفه.
    for (final sec in const ['courses', 'openRequests', 'groups']) {
      try {
        final all = await DesktopApiService().feed(section: sec);
        final key = sec == 'openRequests' ? 'openRequests' : sec;
        final allCount = ((all[key] as List?) ?? const []).length;
        final filtered = await DesktopApiService().feed(
          section: sec,
          categoryGroupId: 'academic',
          categoryOptionId: 'primary',
        );
        final fCount = ((filtered[key] as List?) ?? const []).length;
        print('WALK_CATEGORY $sec all=$allCount filtered=$fCount');
      } catch (e) {
        print('WALK_CATEGORY $sec error=$e');
      }
    }

    // فحص عقود الدوال اللي البازل الجديد بيعتمد عليها (إشعارات/رسائل/وضع الحساب).
    try {
      final feed = await DesktopApiService().feed(section: 'notifications');
      final list = (feed['notifications'] as List?) ?? const [];
      final first = list.isNotEmpty && list.first is Map
          ? Map<String, dynamic>.from(list.first as Map)
          : <String, dynamic>{};
      print('WALK_PROBE notifications count=${list.length} keys=${first.keys.toList()}');
      print('WALK_PROBE notifications route=${desktopRouteForNotification(first)}');
    } catch (e) {
      print('WALK_PROBE notifications error=$e');
    }
    try {
      final t = await DesktopActionsService.instance.call('supportMyTickets');
      final items = (t['items'] as List?) ?? const [];
      print('WALK_PROBE messages ok count=${items.length}');
    } catch (e) {
      print('WALK_PROBE messages error=$e');
    }
    try {
      final r = await DesktopApiService().myRole();
      print('WALK_PROBE role=${r['role']}');
    } catch (e) {
      print('WALK_PROBE role error=$e');
    }

    // مقاسات الشاشات: لازم التصميم يتناسب مع 1366 و1920 و2560.
    for (final sz in const [
      [1366.0, 768.0],
      [1920.0, 1080.0],
      [2560.0, 1440.0],
    ]) {
      // سطح إجباري بالمقاس المطلوب: نافذة الـrunner أصغر من 1920/2560،
      // فبنرسم التطبيق بالمقاس الحقيقي جوه نافذة صغيرة ونصوّره كامل.
      forcedSurface.value = Size(sz[0], sz[1]);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      final got = await _captureAt(tester, 'walk-size-${sz[0].toInt()}-home.png', Size(sz[0], sz[1]));
      print('WALK_SIZE ${sz[0].toInt()}x${sz[1].toInt()} captured=$got rail=${find.byKey(const ValueKey('desktop-rail')).evaluate().isNotEmpty}');
    }
    // نرجّع المقاس الافتراضي للجولة.
    forcedSurface.value = null;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }

    final results = <Map<String, dynamic>>[];
    for (final r in kRoutes) {
      final route = r[0];
      final name = r[1];
      final expectsData = r[2] == 'yes';
      try {
        final ctx = tester.element(find.byType(Scaffold).first);
        GoRouter.of(ctx).go(route);
      } catch (e) {
        // لو مفيش Scaffold (شاشة غلط) بنكمل من أول عنصر متاح.
        try {
          final ctx = tester.element(find.byType(NavigationRail).evaluate().isNotEmpty
              ? find.byType(NavigationRail).first
              : find.byType(NavigationBar).first);
          GoRouter.of(ctx).go(route);
        } catch (_) {}
      }
      // وقت للتحميل والبناء.
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.pump(const Duration(milliseconds: 600));

      final texts = _texts();
      final bad = texts.where((t) => _badMarkers.any((m) => t.contains(m))).toList();
      final cards = _cards();
      await _capture(tester, 'walk-$name.png');
      results.add({
        'route': route,
        'opened': find.byType(Scaffold).evaluate().isNotEmpty,
        'cards': cards,
        'expectsData': expectsData,
        'badText': bad,
        'texts': texts,
      });
      print('WALK $route cards=$cards bad=${bad.isEmpty ? "-" : bad.join("/")}');
    }

    File('ui-walk-report.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));

    final broken = results.where((r) => (r['badText'] as List).isNotEmpty || r['opened'] == false).toList();
    final emptyExpected = results.where((r) => r['expectsData'] == true && (r['cards'] as int) == 0 && (r['badText'] as List).isEmpty).toList();
    print('WALK_SUMMARY total=${results.length} broken=${broken.length} emptyButExpectedData=${emptyExpected.length}');
    for (final b in broken) {
      print('WALK_BROKEN ${b['route']} :: ${(b['badText'] as List).join(" | ")}');
    }
    for (final b in emptyExpected) {
      print('WALK_EMPTY ${b['route']} :: ${(b['texts'] as List).take(3).join(" | ")}');
    }

    ErrorWidget.builder = originalErrorWidgetBuilder;
    print('WALK_DONE');
  });
}
