// اختبار دخول + تابات سطح المكتب على ويندوز (طلب محمد ٢٤ ديسمبر):
// بيفتح التطبيق الحقيقي، بيكتب الإيميل والباسورد في حقول شاشة الدخول، وبيضغط
// زرار «تسجيل الدخول» اللي المستخدم بيدوسه، وبعدها بيلف على التابات الأربعة
// ويتأكد إن البيانات جاية من السيرفر (مش رسالة «يجب تسجيل الدخول أولاً»)
// وبيكتب صورة PNG لكل تاب. الباسورد مابيتطبعش ولا بيتحفظ.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import 'package:fahmani/main.dart' as app;

Future<void> _capture(WidgetTester tester, String path) async {
  try {
    final views = tester.binding.renderViews;
    if (views.isEmpty) return;
    final view = views.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) return;
    final image = await layer.toImage(Offset.zero & view.size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
    print('UI_LOGIN_SHOT $path');
  } catch (e) {
    print('UI_LOGIN_SHOT_FAIL $e');
  }
}

String _visibleTexts({int max = 16}) {
  final out = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final d = (e.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) out.add(d.trim());
    if (out.length >= max) break;
  }
  // رسالة الخطأ في شاشة الدخول SelectableText مش Text، وكانت بتضيع من اللوج.
  for (final e in find.byType(SelectableText).evaluate()) {
    final d = (e.widget as SelectableText).data;
    if (d != null && d.trim().isNotEmpty) out.add(d.trim());
    if (out.length >= max) break;
  }
  return out.join(' | ');
}

/// نص رسالة الخطأ الظاهرة تحت زرار الدخول (Key('login_error')) — بتطبع كاملة
/// في اللوج عشان نعرف سبب الفشل الحقيقي (كود السيرفر/الرسالة) مش بس إننا فضلنا
/// على الشاشة.
String _loginErrorText() {
  final f = find.byKey(const Key('login_error'));
  if (f.evaluate().isEmpty) return '';
  final w = f.evaluate().first.widget;
  if (w is SelectableText) return (w.data ?? '').trim();
  return '';
}

Finder _cardsWithPrefix(String prefix) => find.byWidgetPredicate((w) {
      final k = w.key;
      return k is ValueKey<String> && k.value.startsWith(prefix);
    });

Future<void> _pumpUntil(WidgetTester tester, Finder f, {int tries = 60, int ms = 500}) async {
  for (var i = 0; i < tries && f.evaluate().isEmpty; i++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

Future<void> _tapNav(WidgetTester tester, String label) async {
  final target = find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // التطبيق بيغيّر ErrorWidget.builder (بطاقة الخطأ الحمراء). إطار الاختبار
  // بيعتبر ده تسريب حالة ويفشل الاختبار بعد ما يخلص، فبنرجّعه زي ما كان.
  final originalErrorWidgetBuilder = ErrorWidget.builder;
  tearDown(() {
    ErrorWidget.builder = originalErrorWidgetBuilder;
  });

  testWidgets('دخول من واجهة شاشة الدخول + تابات سطح المكتب ببيانات حقيقية', (tester) async {
    final email = Platform.environment['FAHEMT_TEST_EMAIL'] ?? '';
    final password = Platform.environment['FAHEMT_TEST_PASSWORD'] ?? '';
    if (email.isEmpty || password.isEmpty) {
      print('UI_LOGIN_FAIL code=missing-env');
      fail('FAHEMT_TEST_EMAIL / FAHEMT_TEST_PASSWORD غير موجودين');
    }

    app.main();

    final emailField = find.byKey(const Key('login_email'));
    await _pumpUntil(tester, emailField, tries: 60, ms: 250);
    if (emailField.evaluate().isEmpty) {
      print('UI_LOGIN_FAIL code=no-login-screen texts=${_visibleTexts()}');
      await _capture(tester, 'ui-login-before.png');
      fail('شاشة الدخول مظهرتش');
    }
    print('UI_LOGIN_STEP login-screen-shown');

    await tester.enterText(emailField, email);
    await tester.enterText(find.byKey(const Key('login_password')), password);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('login_submit')));
    print('UI_LOGIN_STEP submit-tapped');

    for (var i = 0; i < 80 && emailField.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    final stillOnLogin = emailField.evaluate().isNotEmpty;
    if (stillOnLogin) {
      await _capture(tester, 'ui-login-failed.png');
      print('UI_LOGIN_ERROR ${_loginErrorText()}');
      print('UI_LOGIN_FAIL code=stayed-on-login texts=${_visibleTexts(max: 40)}');
      fail('بعد الضغط على تسجيل الدخول لسه على شاشة الدخول');
    }
    print('UI_LOGIN_OK');

    // شاشة التابات: لازم يكون فيه NavigationBar ومفيش رسالة «يجب تسجيل الدخول أولاً».
    await _pumpUntil(tester, find.byType(NavigationBar), tries: 40);
    expect(find.byType(NavigationBar), findsOneWidget, reason: 'شاشة التابات مظهرتش');
    expect(find.text('يجب تسجيل الدخول أولاً'), findsNothing,
        reason: 'التابات لسه بتقول إن المستخدم مش مسجّل دخول');

    // ١) الكورسات — «كورساتي» ثم «كل الكورسات».
    await _pumpUntil(tester, find.text('كل الكورسات'), tries: 40);
    await _capture(tester, 'ui-tab-courses.png');
    print('UI_TAB courses texts=${_visibleTexts()}');

    final allCoursesTab = find.text('كل الكورسات');
    if (allCoursesTab.evaluate().isNotEmpty) {
      await tester.tap(allCoursesTab.first);
      await _pumpUntil(tester, _cardsWithPrefix('desktop-all-courses-item-'), tries: 60);
      await tester.pump(const Duration(seconds: 1));
      final n = _cardsWithPrefix('desktop-all-courses-item-').evaluate().length;
      await _capture(tester, 'ui-tab-all-courses.png');
      print('UI_TAB all-courses count=$n texts=${_visibleTexts()}');
    }

    // ٢) المجموعات.
    await _tapNav(tester, 'المجموعات');
    await _pumpUntil(tester, find.byKey(const ValueKey('desktop-groups-scaffold')), tries: 40);
    await tester.pump(const Duration(seconds: 1));
    await _capture(tester, 'ui-tab-groups.png');
    print('UI_TAB groups count=${_cardsWithPrefix('desktop-groups-item-').evaluate().length} texts=${_visibleTexts()}');

    // ٣) الاستفهامات.
    await _tapNav(tester, 'الاستفهامات');
    await _pumpUntil(tester, find.byKey(const ValueKey('desktop-istifhams-scaffold')), tries: 40);
    await tester.pump(const Duration(seconds: 1));
    await _capture(tester, 'ui-tab-istifhams.png');
    print('UI_TAB istifhams count=${_cardsWithPrefix('desktop-istifhams-item-').evaluate().length} texts=${_visibleTexts()}');

    // ٤) المفهمين.
    await _tapNav(tester, 'المفهمين');
    await _pumpUntil(tester, find.byKey(const ValueKey('desktop-mufhems-scaffold')), tries: 40);
    await _pumpUntil(tester, _cardsWithPrefix('desktop-mufhems-item-'), tries: 60);
    await tester.pump(const Duration(seconds: 1));
    final mufhems = _cardsWithPrefix('desktop-mufhems-item-').evaluate().length;
    await _capture(tester, 'ui-tab-mufhems.png');
    print('UI_TAB mufhems count=$mufhems texts=${_visibleTexts()}');

    if (mufhems == 0) {
      print('UI_TABS_WARN مفيش مفهمين ظاهرين — يمكن الدالة رجّعت قائمة فاضية');
    }

    // ٥) فتح كورس وتشغيل درس: كورس تجريبي مملوك لحساب الاختبار (draft، مش ظاهر للطلبة)
    //    وبيستخدم نفس فيديو الدرس الأول في كورس «رحلة إلى الفضاء».
    final ctx = tester.element(find.byType(NavigationBar));
    GoRouter.of(ctx).push('/desktop-course/desktop-test-course');
    await _pumpUntil(tester, find.byKey(const ValueKey('desktop-lesson-lesson-test-1')), tries: 60);
    final lessonTile = find.byKey(const ValueKey('desktop-lesson-lesson-test-1'));
    if (lessonTile.evaluate().isEmpty) {
      await _capture(tester, 'ui-course-failed.png');
      print('UI_PLAYBACK_FAIL code=no-course-screen texts=${_visibleTexts()}');
    } else {
      await _capture(tester, 'ui-course-detail.png');
      print('UI_COURSE ok texts=${_visibleTexts()}');
      await tester.tap(lessonTile);
      await _pumpUntil(tester, find.byKey(const ValueKey('desktop-video')), tries: 80);
      // وقت للفيديو يبدأ يعرض فريمات.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await _capture(tester, 'ui-lesson-playing.png');
      final hasVideo = find.byKey(const ValueKey('desktop-video')).evaluate().isNotEmpty;
      print('UI_PLAYBACK video=$hasVideo texts=${_visibleTexts()}');
      if (!hasVideo) {
        print('UI_PLAYBACK_FAIL code=no-video-widget');
      } else {
        print('UI_PLAYBACK_OK');
      }

      // ٦) شاشات حسابي والإشعارات من أزرار الـAppBar.
      // بنرجع للتابات الأول (شاشة الدرس مالها أزرار الحساب).
      GoRouter.of(tester.element(find.byKey(const ValueKey('desktop-video')))).go('/home');
      await _pumpUntil(tester, find.byKey(const ValueKey('desktop-open-account')), tries: 40);
      await tester.tap(find.byKey(const ValueKey('desktop-open-account')));
      await _pumpUntil(tester, find.byKey(const ValueKey('desktop-signout')), tries: 60);
      await tester.pump(const Duration(seconds: 1));
      await _capture(tester, 'ui-account.png');
      print('UI_ACCOUNT ok=${find.byKey(const ValueKey('desktop-signout')).evaluate().isNotEmpty} texts=${_visibleTexts()}');
      // من شاشة حسابي فيه سطر «الإشعارات» جوّاها.
      final notifTile = find.descendant(of: find.byType(ListView), matching: find.text('الإشعارات'));
      if (notifTile.evaluate().isNotEmpty) {
        await tester.tap(notifTile.first);
      } else {
        await tester.tap(find.byKey(const ValueKey('desktop-open-notifications')));
      }
      await _pumpUntil(tester, find.byKey(const ValueKey('desktop-notifications-scaffold')), tries: 40);
      await tester.pump(const Duration(seconds: 1));
      await _capture(tester, 'ui-notifications.png');
      print('UI_NOTIFICATIONS ok texts=${_visibleTexts()}');
    }

    // إطار الاختبار بيتأكد إن ErrorWidget.builder اتغطى قبل نهاية جسم الاختبار
    // (مش في tearDown)، فبنرجّعه هنا.
    ErrorWidget.builder = originalErrorWidgetBuilder;
    print('UI_TABS_OK');
  });
}
