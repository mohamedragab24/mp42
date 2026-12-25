import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/device_lock_service.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/auth_service.dart';
import '../services/desktop_api_service.dart';
import '../services/rest_auth_service.dart';
import '../services/auth_state.dart';
import '../services/firebase_bootstrap.dart';
import '../services/active_istifham.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';
import '../services/error_center.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;

  /// W-06: جلسة موجودة بس مش قادرين نتأكد منها (نت مقطوع) — بنعرض إعادة محاولة
  /// بدل ما نحول المستخدم لشاشة الدخول من جديد.
  bool get _needsSessionRetry => Platform.isWindows && AuthState.windowsOffline.value;

  Future<void> _retrySession() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await AuthState.retryWindowsSession();
    if (!mounted) return;
    setState(() => _loading = false);
    if (AuthState.windowsSignedIn.value) {
      context.go('/home');
    } else if (AuthState.windowsOffline.value) {
      setState(() => _error = 'لسه مفيش نت. اتأكد من الاتصال وجرّب تاني.');
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  /// دخول ويندوز: Identity Toolkit REST (بيشتغل من غير أي حزمة Firebase أصلية)،
  /// وبعده بنتحقق إن السيرفر شايف الجلسة وبيجيب ملخص الحساب (desktopBootstrap).
  Future<void> _signInWindows(String email, String password) async {
    try {
      final session = await RestAuthService().signIn(email, password);
      debugPrint('LOGIN_DIAG step=rest-signin-ok uid=${session.uid}');
      Map<String, dynamic> data;
      try {
        data = await DesktopApiService().bootstrap(session.idToken);
        debugPrint('LOGIN_DIAG step=bootstrap-ok keys=${data.keys.join(",")}');
      } catch (_) {
        // الدخول نجح بس السيرفر رفض التحقق (واقع/500): مفيش جلسة تتحفظ،
        // ومفيش دخول للرئيسية — المستخدم يفضل على شاشة الدخول (W-05).
        await RestAuthService().signOut();
        AuthState.markSignedOut();
        rethrow;
      }
      // الجلسة بتتحفظ بعد التحقق بس (W-05).
      await RestAuthService().persist();
      // W-38: قفل الجهاز — نفس الحساب على جهاز ويندوز تاني بيقفل على شاشة
      // «الحساب مسجّل على جهاز آخر» مع مسار طلب النقل.
      final lock = await DeviceLockService.claim();
      debugPrint('LOGIN_DIAG step=device-lock locked=${lock.locked} unknown=${lock.unknown}');
      if (lock.locked) {
        AuthState.markSignedIn();
        if (!mounted) return;
        setState(() => _loading = false);
        context.go('/desktop-device-locked');
        return;
      }
      // A-01: مقدرناش نتأكد من الجهاز (شبكة) → مفيش دخول للمحتوى.
      if (lock.unknown) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = lock.message.isNotEmpty
              ? lock.message
              : 'مش قادرين نتأكد من الجهاز. اتأكد من الإنترنت واضغط «دخول» تاني.';
        });
        return;
      }
      final profile = (data['profile'] as Map?) ?? const {};
      final name = (profile['fullName'] ?? '').toString();

      // الحالة بتتعلّم قبل التنقل عشان الراوتر مايرجّعش لشاشة الدخول.
      AuthState.setProfile(
        name: name,
        mail: email,
        id: session.uid,
        tel: (profile['phone'] ?? '').toString(),
        pub: (profile['publicId'] ?? '').toString(),
      );
      AuthState.markSignedIn();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
      });
      if (name.isNotEmpty) {
        // إشعار خفيف بالاسم من غير ما نعلّق التنقل على Firestore (مفيش تنفيذ على ويندوز).
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('أهلًا $name'), duration: const Duration(seconds: 2)),
        );
      }
      context.go('/home');
    } on RestAuthException catch (e) {
      if (!mounted) return;
      // تشخيص: الكود الحقيقي والتفاصيل التقنية في السجل (مفيش باسورد هنا).
      debugPrint('LOGIN_DIAG kind=rest code=${e.code} msg=${e.messageAr} detail=${e.detail ?? ""}');
      setState(() {
        _loading = false;
        _error = e.messageAr;
      });
    } on DesktopApiException catch (e) {
      if (!mounted) return;
      debugPrint('LOGIN_DIAG kind=api code=${e.code} msg=${e.message}');
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      debugPrint('LOGIN_DIAG kind=other err=$e');
      setState(() {
        _loading = false;
        _error = 'تعذّر تسجيل الدخول: $e';
      });
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;

    if (email.isEmpty) {
      setState(() {
        _error = 'اكتب البريد الإلكتروني';
      });
      return;
    }

    if (password.isEmpty) {
      setState(() {
        _error = 'اكتب كلمة المرور';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    // ويندوز: حزم firebase_auth/cloud_firestore مالهاش تنفيذ، فالدخول بيتم على
    // Identity Toolkit REST وبعده بنجيب بيانات الحساب من دوال السيرفر.
    if (Platform.isWindows) {
      await _signInWindows(email, password);
      return;
    }

    try {
      // A-11: ١٢ ثانية بس في الواجهة؛ تهيئة Firebase بتكمل في الخلفية.
      final firebaseReady = await FirebaseBootstrap.instance.waitUntilReady(
        timeout: const Duration(seconds: 12),
      );
      if (!firebaseReady) {
        final details = FirebaseBootstrap.instance.lastError;
        throw FirebaseAuthException(
          code: 'firebase-not-ready',
          message: details.isEmpty
              ? 'لم تكتمل تهيئة خدمات Firebase بعد.'
              : 'لم تكتمل تهيئة Firebase: $details',
        );
      }

      final cred = await _auth.signIn(email, password);

      final user = cred.user;

      if (user == null) {
        throw FirebaseAuthException(
          code: 'user-null',
          message: 'تعذر الحصول على بيانات المستخدم بعد نجاح تسجيل الدخول',
        );
      }

      // Firestore profile sync must not make a successful Firebase Auth login
      // look like a failed login. If Firestore rules/network fail, continue to
      // the home screen and let the profile sync recover later.
      try {
        await FirestoreService().ensureUserProfile(
          uid: user.uid,
          name: user.displayName,
          email: user.email,
          phone: user.phoneNumber,
        ).timeout(const Duration(seconds: 8));
      } catch (_) {
        // Auth succeeded. Do not block the user because profile persistence
        // is a separate Firestore operation.
      }

      // قفل الجهاز الواحد: لو الحساب مسجّل على جهاز آخر نخرّج المستخدم ونعرض السبب
      final lock = await DeviceLockService.claim();
      if (lock.locked) {
        // يبقى مسجل الدخول لكن محجوبًا: شاشة طلب اعتماد الجهاز الجديد
        if (!mounted) return;
        context.go('/device-locked');
        return;
      }

      if (!mounted) return;

      // بعد الدخول: الإشعار/الديب لينك المعلّق، وإلا الاستفهام الحالي، وإلا الرئيسية.
      final next = await ActiveIstifham.routeAfterAuth();
      if (!mounted) return;
      context.go(next);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      String message;

      switch (e.code) {
        case 'invalid-email':
          message = 'البريد الإلكتروني غير صحيح';
          break;

        case 'user-not-found':
          message = 'لا يوجد حساب بهذا البريد الإلكتروني';
          break;

        case 'wrong-password':
          message = 'كلمة المرور غير صحيحة';
          break;

        case 'invalid-credential':
          message = 'البريد الإلكتروني أو كلمة المرور غير صحيحة';
          break;

        case 'user-disabled':
          message = 'تم تعطيل هذا الحساب';
          break;

        case 'too-many-requests':
          message = 'تمت محاولات تسجيل دخول كثيرة، حاول لاحقًا';
          break;

        case 'network-request-failed':
          message = 'تحقق من اتصال الإنترنت وحاول مرة أخرى';
          break;

        case 'firebase-not-ready':
          message = e.message?.isNotEmpty == true
              ? e.message!
              : 'لم تكتمل تهيئة Firebase بعد. حاول مرة أخرى.';
          break;

        case 'operation-not-allowed':
          message =
              'تسجيل الدخول بالبريد الإلكتروني غير مفعّل في Firebase';
          break;

        case 'channel-error':
        case 'network-error':
          message = 'تعذّر الاتصال بخدمة تسجيل الدخول. اتأكد من الإنترنت وجرّب تاني.';
          break;

        case 'internal-error':
        case 'unknown':
        case 'unknown-error':
          message = 'تعذّر تسجيل الدخول. جرّب تاني، ولو استمرت المشكلة ابعتلنا التفاصيل.';
          break;

        case 'configuration-not-found':
        case 'invalid-api-key':
        case 'api-not-available':
        case 'app-not-authorized':
          message = 'إعداد تسجيل الدخول غير مكتمل على النسخة دي. حدّث التطبيق أو كلّم الدعم.';
          break;

        case 'user-null':
          message = 'تم الدخول بس مقدرناش نقرأ بيانات حسابك. جرّب تاني.';
          break;

        default:
          // أي كود مش معروف: رسالة عربية عامة للمستخدم، والكود الحقيقي يروح للسجل.
          message = 'تعذّر تسجيل الدخول. جرّب تاني، ولو استمرت المشكلة ابعتلنا التفاصيل.';
      }

      // الأخطاء التقنية (إعداد Firebase/الشبكة) تظهر فورًا بسببها والمطلوب لحلها
      if (const ['firebase-not-ready', 'operation-not-allowed', 'app-not-authorized', 'internal-error', 'unknown', 'user-null'].contains(e.code) ||
          message.startsWith('تعذر تسجيل الدخول')) {
        ErrorCenter.instance.report(e, where: 'تسجيل الدخول');
      }
      setState(() {
        _error = message;
      });
    } catch (e, st) {
      if (!mounted) return;

      final err = ErrorCenter.instance.report(e, where: 'تسجيل الدخول', stack: st);
      setState(() {
        _error = err.title;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/images/logo.png', width: 64, height: 64)),

              const SizedBox(height: 22),

              Text(
                'أهلًا بعودتك',
                style: Theme.of(context).textTheme.headlineMedium,
              ),

              const SizedBox(height: 6),

              const Text(
                'سجّل الدخول للمتابعة من حيث توقفت',
                style: TextStyle(
                  color: AppColors.muted,
                ),
              ),

              const SizedBox(height: 26),

              TextField(
                key: const Key('login_email'),
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني',
                  hintText: 'example@email.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),

              const SizedBox(height: 14),

              TextField(
                key: const Key('login_password'),
                controller: _passCtrl,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!_loading) {
                    _submit();
                  }
                },
                decoration: InputDecoration(
                  labelText: 'كلمة المرور',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        _obscurePassword = !_obscurePassword;
                      });
                    },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),

              if (_needsSessionRetry) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.paperDim,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('مش قادرين نتأكد من الجلسة. اتأكد من الإنترنت وجرّب تاني.'),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _loading ? null : _retrySession,
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.coral.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        _error!,
                        key: const Key('login_error'),
                        style: const TextStyle(
                          color: AppColors.coral,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: _error!));
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم نسخ الخطأ')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('نسخ الخطأ'),
                      ),
                    ],
                  ),
                ),
              ],

              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _loading
                      ? null
                      : () => context.push('/forgot-password'),
                  child: const Text('نسيت كلمة المرور؟'),
                ),
              ),

              const SizedBox(height: 8),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('login_submit'),
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primaryDark,
                          ),
                        )
                      : const Text('تسجيل الدخول'),
                ),
              ),

              const SizedBox(height: 12),
              Center(
                child: TextButton(
                  onPressed: _loading ? null : () => context.push('/signup'),
                  child: const Text('مستخدم جديد؟ أنشئ حسابك الآن', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent)),
                ),
              ),

              const SizedBox(height: 20),

            ],
          ),
        ),
      ),
    );
  }
}
