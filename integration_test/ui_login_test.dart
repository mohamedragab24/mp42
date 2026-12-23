// اختبار دخول من الواجهة نفسها على ويندوز (طلب محمد ٢٤ ديسمبر):
// بيفتح التطبيق الحقيقي، بيكتب الإيميل والباسورد في حقول شاشة الدخول، وبيدوس
// زرار «تسجيل الدخول» اللي المستخدم بيدوسه — من غير أي مسار تشخيص جانبي.
// بينجح لما الشاشة تسيب شاشة الدخول (يعني مفيش redirect loop) وبيكتب صورة PNG
// من الشاشة اللي وصلها. الباسورد مابيتطبعش ولا بيتحفظ.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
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

String _visibleTexts() {
  final out = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final d = (e.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) out.add(d.trim());
    if (out.length >= 14) break;
  }
  return out.join(' | ');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // التطبيق بيغيّر ErrorWidget.builder (بطاقة الخطأ الحمراء). إطار الاختبار
  // بيعتبر ده تسريب حالة ويفشل الاختبار بعد ما يخلص، فبنرجّعه زي ما كان.
  final originalErrorWidgetBuilder = ErrorWidget.builder;
  tearDown(() {
    ErrorWidget.builder = originalErrorWidgetBuilder;
  });

  testWidgets('دخول من واجهة شاشة الدخول على ويندوز', (tester) async {
    final email = Platform.environment['FAHEMT_TEST_EMAIL'] ?? '';
    final password = Platform.environment['FAHEMT_TEST_PASSWORD'] ?? '';
    if (email.isEmpty || password.isEmpty) {
      print('UI_LOGIN_FAIL code=missing-env');
      fail('FAHEMT_TEST_EMAIL / FAHEMT_TEST_PASSWORD غير موجودين');
    }

    app.main();

    final emailField = find.byKey(const Key('login_email'));
    for (var i = 0; i < 60 && emailField.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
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
    // وقت إضافي للانتقال وبناء الشاشة اللي بعد الدخول.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    final stillOnLogin = emailField.evaluate().isNotEmpty;
    await _capture(tester, stillOnLogin ? 'ui-login-failed.png' : 'ui-login-home.png');
    print('UI_LOGIN_TEXT ${_visibleTexts()}');

    if (stillOnLogin) {
      print('UI_LOGIN_FAIL code=stayed-on-login');
      fail('بعد الضغط على تسجيل الدخول لسه على شاشة الدخول');
    }
    print('UI_LOGIN_OK');
  });
}
