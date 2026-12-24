import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fahmani/services/update_session.dart';
import 'package:fahmani/services/update_verifier.dart';

/// التحقق قبل التثبيت: ملف تحديث بحجم/بصمة مختلفين ميتثبتش خالص.
void main() {
  late Directory dir;
  late File file;
  final bytes = utf8.encode('fahemt installer bytes');
  final sha = sha256.convert(bytes).toString();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fahemt-update-test');
    file = File('${dir.path}${Platform.pathSeparator}FahemtSetup-1.1.999.exe');
    await file.writeAsBytes(bytes);
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('حجم وبصمة مطابقين → مقبول', () async {
    final r = await UpdateVerifier.verify(
      path: file.path,
      expectedSize: bytes.length,
      expectedSha256: sha,
    );
    expect(r.ok, isTrue);
    expect(r.actualSha256, sha);
  });

  test('بصمة مختلفة → مرفوض', () async {
    final r = await UpdateVerifier.verify(
      path: file.path,
      expectedSize: bytes.length,
      expectedSha256: 'a' * 64,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('sha256'));
  });

  test('حجم مختلف → مرفوض قبل حساب البصمة', () async {
    final r = await UpdateVerifier.verify(
      path: file.path,
      expectedSize: bytes.length + 10,
      expectedSha256: sha,
    );
    expect(r.ok, isFalse);
    expect(r.reason, contains('حجم'));
  });

  test('ملف مش موجود → مرفوض', () async {
    final r = await UpdateVerifier.verify(path: '${dir.path}/nope.exe', expectedSha256: sha);
    expect(r.ok, isFalse);
  });

  test('مستند قديم من غير sha256 → الحجم بس', () async {
    final r = await UpdateVerifier.verify(path: file.path, expectedSize: bytes.length);
    expect(r.ok, isTrue);
  });

  test('بصمة بصيغة sha256: بادئة بتتقبل', () async {
    final r = await UpdateVerifier.verify(path: file.path, expectedSha256: 'sha256:$sha');
    expect(r.ok, isTrue);
  });

  test('جلسة واحدة: النسخة اللي اتعالجت مش بتتعرض تاني', () {
    UpdateSession.reset();
    expect(UpdateSession.isHandled(3136), isFalse);
    UpdateSession.markHandled(3136);
    expect(UpdateSession.isHandled(3136), isTrue);
    expect(UpdateSession.isHandled(3137), isFalse);
    UpdateSession.reset();
    expect(UpdateSession.isHandled(3136), isFalse);
  });
}
