import 'dart:io' show Platform;
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/device/windows_fingerprint.dart';
import 'api_functions.dart';
import 'desktop_api_service.dart';
import 'device_binding_service.dart';

/// الحساب يعمل على جهاز واحد فقط داخل التطبيق.
/// الخادم (claimDeviceSession) يحجز الحساب لأول جهاز، ويرفض أي جهاز آخر برمز device-locked.
class DeviceLockResult {
  final bool locked;
  final String message;
  /// A-01: مقدرناش نتأكد (شبكة/سيرفر). مش معناها إن الحساب مفتوح.
  final bool unknown;
  const DeviceLockResult({this.locked = false, this.message = '', this.unknown = false});
}

class DeviceLockService {
  /// بند 5.4: إشارة الحجب موجودة في DeviceBindingService (بتترفع من api_functions).
  static ValueNotifier<bool> get lockedSignal => DeviceBindingService.lockedSignal;

  static const _kId = 'fahmt_device_id';
  static const _msg = 'هذا الحساب مسجّل على جهاز آخر. لا يمكن استخدام نفس الحساب على أكثر من جهاز. تواصل مع الدعم لنقل الحساب لجهازك الجديد.';

  static Future<String> _deviceId() async {
    final sp = await SharedPreferences.getInstance();
    var id = sp.getString(_kId);
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      id = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
      await sp.setString(_kId, id);
    }
    return id;
  }

  /// معرّف الجهاز للاستخدام العام (جلسة تشغيل الفيديو على سطح المكتب مربوطة بيه).
  static Future<String> deviceId() => _deviceId();

  static const _kSession = 'fahmt_session_id';

  /// A-06: معرّف جلسة المشاهدة — ثابت لكل تثبيت، بيتولد أول مرة، وبيتبعت مع كل
  /// نداء تشغيل عشان السيرفر يسمح بجلسة واحدة لكل جهاز.
  static Future<String> sessionId() async {
    final sp = await SharedPreferences.getInstance();
    var id = sp.getString(_kSession);
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      id = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
      await sp.setString(_kSession, id);
    }
    return id;
  }

  /// كود قصير ثابت للجهاز (من معرّفه المحفوظ) يظهر في العلامة المائية لتتبع أي تسريب لجهاز بعينه.
  static Future<String> shortCode() async => (await _deviceId()).substring(0, 6).toUpperCase();

  /// بصمة تسمح بالتعرف على نفس الهاتف بعد إعادة تثبيت التطبيق (يضيع المعرّف المحفوظ).
  static Future<({String fingerprint, String name})> _fingerprint() async {
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        final fp = [a.brand, a.manufacturer, a.model, a.device, a.hardware, a.board, a.product].join('|');
        return (fingerprint: fp, name: '${a.brand} ${a.model}');
      }
      if (Platform.isWindows) {
        // W-38: بصمة ويندوز = sha256(MachineGuid + GUID التطبيق) من
        // windows_fingerprint.dart، ثابتة مع إعادة التشغيل وتحديثات ويندوز.
        final w = windowsDevice();
        return (fingerprint: w.fingerprint, name: w.label);
      }
      if (Platform.isIOS) {
        final i = await info.iosInfo;
        return (fingerprint: 'ios|${i.identifierForVendor ?? ''}', name: i.utsname.machine);
      }
    } catch (_) {}
    return (fingerprint: '', name: 'جهاز');
  }

  /// طلب رسمي لاعتماد هذا الجهاز (تراجعه الإدارة). يرجع null لو نجح، أو رسالة الخطأ.
  static Future<String?> requestChange(String reason) async {
    try {
      final id = await _deviceId();
      final fp = await _fingerprint();
      if (Platform.isWindows) {
        // ويندوز مالوش Firebase Functions: نفس الدالة عبر REST /api/fn/<name>.
        await DesktopApiService().call('requestDeviceChange', {
          'deviceId': id,
          'fingerprint': fp.fingerprint,
          'deviceName': fp.name,
          'reason': reason,
        });
        return null;
      }
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('requestDeviceChange').call<Map<String, dynamic>>({
        'deviceId': id,
        'fingerprint': fp.fingerprint,
        'deviceName': fp.name,
        'reason': reason,
      });
      return null;
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'تعذر إرسال الطلب';
    } catch (_) {
      return 'تعذر إرسال الطلب';
    }
  }

  /// حالة آخر طلب: none | pending | approved | rejected (+ ملاحظة الإدارة).
  static Future<({String status, String note})> requestStatus() async {
    if (Platform.isWindows) {
      try {
        final r = await DesktopApiService().call('getDeviceRequestStatus', const {});
        return (status: (r['status'] ?? 'none').toString(), note: (r['note'] ?? '').toString());
      } catch (_) {
        return (status: 'none', note: '');
      }
    }
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('getDeviceRequestStatus').call<Map<String, dynamic>>();
      return (status: (r.data['status'] ?? 'none').toString(), note: (r.data['note'] ?? '').toString());
    } catch (_) {
      return (status: 'none', note: '');
    }
  }

  /// يحجز الحساب لهذا الجهاز أو يرفض. أي خطأ آخر (شبكة/خادم قديم) لا يمنع الدخول.
  static Future<DeviceLockResult> claim() async {
    // W-38: على ويندوز مفيش FirebaseAuth.currentUser (الدخول جلسة REST)، فالحاجز
    // القديم كان بيرجّع «مش مقفول» فورًا. بنستخدم بصمة الجهاز والنداء عبر REST.
    if (Platform.isWindows) {
      try {
        final id = await _deviceId();
        debugPrint('LOGIN_DIAG device-lock step=device-id ok len=${id.length}');
        final fp = await _fingerprint();
        debugPrint('LOGIN_DIAG device-lock step=fingerprint len=${fp.fingerprint.length} name=${fp.name}');
        // محاولتين بمهلة ٤٥ ثانية: تسامح مع شبكة بطيئة، والقفل نفسه مايتغيرش.
        Object? lastError;
        for (var attempt = 1; attempt <= 2; attempt++) {
          try {
            await DesktopApiService().call(
              'claimDeviceSession',
              // §9.2: المنصة مع كل طلب ربط جهاز على ويندوز.
              {
                'deviceId': id,
                // deviceHash = بصمة sha256(MachineGuid + GUID التطبيق).
                'deviceHash': fp.fingerprint,
                'fingerprint': fp.fingerprint,
                'deviceName': fp.name,
                'platform': 'windows',
              },
              const Duration(seconds: 45),
            );
            debugPrint('LOGIN_DIAG device-lock step=claim-ok attempt=$attempt');
            return const DeviceLockResult();
          } on DesktopApiException catch (e) {
            debugPrint('LOGIN_DIAG device-lock api-error attempt=$attempt code=${e.code} msg=${e.message}');
            if (e.code == 'device-locked') {
              return DeviceLockResult(locked: true, message: e.message.isEmpty ? _msg : e.message);
            }
            lastError = e;
          } catch (e) {
            // نوع الاستثناء مهم: TimeoutException أو MissingPluginException مش نفس
            // خطأ السيرفر، وكل واحد له إصلاح مختلف.
            debugPrint('LOGIN_DIAG device-lock other-error attempt=$attempt type=${e.runtimeType} err=$e');
            lastError = e;
          }
        }
        // A-01: فضلنا مش قادرين نتأكد بعد محاولتين — الدخول ممنوع، والرسالة
        // بتوضّح نوع المشكلة والكود بدل رسالة مبهمة.
        final detail = switch (lastError) {
          DesktopApiException e => '${e.code}${e.message.isEmpty ? '' : ' — ${e.message}'}',
          null => '',
          final other => '${other.runtimeType}',
        };
        return DeviceLockResult(
          unknown: true,
          message: 'تعذّر التحقق من الجهاز بعد محاولتين ($detail). اتأكد من الإنترنت واضغط «دخول» تاني.',
        );
      } catch (e) {
        debugPrint('LOGIN_DIAG device-lock outer-error type=${e.runtimeType} err=$e');
        return DeviceLockResult(
          unknown: true,
          message: 'تعذّر التحقق من الجهاز (${e.runtimeType}). اتأكد من الإنترنت واضغط «دخول» تاني.',
        );
      }
    }
    if (FirebaseAuth.instance.currentUser == null) return const DeviceLockResult();
    try {
      final id = await _deviceId();
      final fp = await _fingerprint();
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('claimDeviceSession').call<Map<String, dynamic>>({
        'deviceId': id,
        'fingerprint': fp.fingerprint,
        'deviceName': fp.name,
        // بند 5.3: السجل بقى مربوط بالبصمة (sha256(ANDROID_ID + الحزمة)).
        'deviceHash': await DeviceBindingService.hash(),
        'platform': await DeviceBindingService.platform(),
      });
      return const DeviceLockResult();
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'device-locked') return DeviceLockResult(locked: true, message: (e.message ?? '').isEmpty ? _msg : e.message!);
      // A-01: فشل شبكة/سيرفر = مش قادرين نتأكد من الجهاز.
      return DeviceLockResult(unknown: true, message: e.message ?? '');
    } catch (_) {
      return const DeviceLockResult(unknown: true);
    }
  }
}
