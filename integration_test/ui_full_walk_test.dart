// جولة فحص كاملة على نسخة ويندوز (طلب محمد: «جربو بقا وخليه مفهوش أي مشاكل»).
// بيدخل بحساب الاختبار، وبيلف على كل شاشة من شاشات الموبايل اللي بتظهر في التطبيق،
// وبيسجّل لكل واحدة: فتحت ولا لأ، النصوص اللي ظهرت، عدد العناصر، وصورة PNG.
// النتيجة بتتكتب في ui-walk-report.json وبتترفع مع البيلد.
import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:ffi/ffi.dart' as ffiutil;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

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
];

/// تغيير مقاس نافذة ويندوز الحقيقية (Win32) — عشان صور المقاسات تبقى بمقاس
/// الشاشة فعلاً، مش سطح اختبار وهمي بيصغّر الرسم.
void _resizeWindow(Size s) {
  if (!Platform.isWindows) return;
  try {
    final u = ffi.DynamicLibrary.open('user32.dll');
    // نافذة Flutter على ويندوز كلاسها معروف — بنلاقيها بالاسم بدل GetActiveWindow
    // (اللي بيرجّع نافذة تانية لما الاختبار يشتغل في الديباجر).
    final findWindow = u.lookupFunction<ffi.IntPtr Function(ffi.Pointer<ffi.Uint16>, ffi.Pointer<ffi.Uint16>),
        int Function(ffi.Pointer<ffi.Uint16>, ffi.Pointer<ffi.Uint16>)>('FindWindowW');
    final setWindowPos = u.lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.IntPtr, ffi.Int32, ffi.Int32, ffi.Int32, ffi.Int32, ffi.Uint32),
        int Function(int, int, int, int, int, int, int)>('SetWindowPos');
    final ptr = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(allocator: ffiutil.calloc);
    final hwnd = findWindow(ptr.cast<ffi.Uint16>(), ffi.nullptr);
    ffiutil.calloc.free(ptr);
    if (hwnd == 0) return;
    // SWP_NOZORDER | SWP_SHOWWINDOW | SWP_FRAMECHANGED
    setWindowPos(hwnd, 0, 0, 0, s.width.toInt(), s.height.toInt(), 0x0004 | 0x0040 | 0x0020);
  } catch (_) {}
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

    // مقاسات الشاشات: لازم التصميم يتناسب مع 1366 و1920 و2560.
    for (final sz in const [
      [1366.0, 768.0],
      [1920.0, 1080.0],
      [2560.0, 1440.0],
    ]) {
      _resizeWindow(Size(sz[0], sz[1]));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      final got = await _capture(tester, 'walk-size-${sz[0].toInt()}-home.png');
      print('WALK_SIZE ${sz[0].toInt()}x${sz[1].toInt()} captured=$got rail=${find.byKey(const ValueKey('desktop-rail')).evaluate().isNotEmpty}');
    }
    // نرجّع المقاس الافتراضي للجولة.
    _resizeWindow(const Size(1366, 768));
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
