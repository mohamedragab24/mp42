import 'screens/verify_phone_screen.dart';
import 'screens/hub_tabs.dart';
import 'screens/my_works_screen.dart';
import 'screens/certificates_screen.dart';
import 'screens/delete_account_screen.dart';
import 'screens/account_locked_screen.dart';
import 'screens/account_payments_screen.dart';
import 'screens/my_complaints_screen.dart';
import 'screens/account_withdrawals_screen.dart';
import 'screens/device_locked_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/home_shell.dart';
import 'screens/course_detail_screen.dart';
import 'screens/lesson_player_screen.dart';
import 'screens/desktop/desktop_course_admin_screen.dart';
import 'screens/desktop/desktop_course_screen.dart';
import 'screens/desktop/desktop_quiz_screen.dart';
import 'screens/desktop/desktop_istifham_actions.dart';
import 'screens/desktop/desktop_messages_screen.dart';
import 'screens/desktop/desktop_teaching_courses.dart';
import 'screens/desktop/desktop_direct_messages.dart';
import 'screens/desktop/desktop_course_create.dart';
import 'screens/desktop/desktop_pdf_screen.dart';
import 'screens/desktop/desktop_group_invites.dart';
import 'screens/desktop/desktop_group_quiz.dart';
import 'screens/desktop/desktop_admin_screens.dart';
import 'screens/desktop/desktop_identity_screen.dart';
import 'screens/desktop/desktop_ledger_screens.dart';
import 'screens/desktop/desktop_checkout_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/desktop/desktop_lesson_screen.dart';
import 'screens/desktop/desktop_more_screens.dart';
import 'screens/desktop/desktop_hub_screens.dart';
import 'screens/desktop/desktop_my_works_screen.dart';
import 'screens/desktop/desktop_works_screen.dart';
import 'screens/desktop/desktop_group_admin_screen.dart';
import 'screens/desktop/desktop_group_screen.dart';
import 'screens/desktop/desktop_session_feedback.dart';
import 'screens/desktop/desktop_group_subscription_screen.dart';
import 'screens/desktop/desktop_session_credit_screen.dart';
import 'screens/desktop/desktop_account_screens.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/change_password_screen.dart';
import 'screens/account_security_screen.dart';
import 'screens/identity_verification_screen.dart';
import 'screens/support_chat_screen.dart';
import 'screens/edit_owner_name_screen.dart';
import 'screens/group_subscription_screen.dart';
import 'screens/live_session_credit_screen.dart';
import 'screens/meeting_screen.dart';
import 'screens/notifications_tab.dart';
import 'screens/admin_contact_screen.dart';
import 'screens/admin_control_center_screen.dart';
import 'screens/verify_email_screen.dart';
import 'screens/group_detail_screen.dart';
import 'screens/group_pdf_screen.dart';
import 'screens/group_video_screen.dart';
import 'screens/group_quiz_screen.dart';
import 'screens/group_manage.dart';
import 'screens/group_space_screen.dart';
import 'screens/course_quiz_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/offline_screen.dart';
import 'dart:io' show Platform;
import 'services/auth_state.dart';
import 'screens/local_video_screen.dart';
import 'screens/desktop/desktop_local_video_screen.dart';
import 'screens/create_course_screen.dart';
import 'screens/add_work_screen.dart';
import 'screens/signup_screen.dart';
import 'screens/lecture_recordings_screen.dart';
import 'screens/groups_tab.dart';
import 'screens/account_tab.dart';
import 'screens/favorites_tab.dart';
import 'services/app_navigator.dart';
import 'services/firebase_bootstrap.dart';
import 'services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'hub/requests_screens.dart';
import 'hub/mufhems_screens.dart';

GoRouter buildRouter() {
  final firebaseBootstrap = FirebaseBootstrap.instance;

  return GoRouter(
    navigatorKey: appNavigatorKey,
    initialLocation: '/',
    refreshListenable: Listenable.merge([
      firebaseBootstrap.ready,
      ConnectivityService.instance.offline,
      // ويندوز: تغيّر حالة جلسة REST لازم يعيد التوجيه فورًا (دخول/خروج/أوفلاين).
      AuthState.windowsSignedIn,
      AuthState.windowsOffline,
    ]),
    redirect: (context, state) {
      final firebaseReady = firebaseBootstrap.ready.value;
      User? currentUser;
      if (firebaseReady) {
        try {
          currentUser = FirebaseAuth.instance.currentUser;
        } catch (_) {
          // Firebase Auth plugin may still be attaching. Treat the user as
          // signed out for routing and let the login screen retry safely.
          currentUser = null;
        }
      }
      // ويندوز: المصدر هو جلسة REST (FirebaseAuth.currentUser دايمًا null هناك)،
      // وإلا كان أي دخول ناجح بيرجع لشاشة الدخول تاني.
      final loggedIn = Platform.isWindows ? AuthState.windowsSignedIn.value : currentUser != null;
      final loggingInRoutes = ['/login', '/signup', '/forgot-password', '/', '/verify-email'];

      // آخر حساب مسجّل: يحتاجه وضع الأوفلاين لعرض تحميلاته بدون Firebase.
      if (loggedIn) {
        // W-08: currentUser! بيرمي دايمًا على ويندوز (الجلسة REST)، فـlast_uid
        // عمره ما كان بيتحفظ. المصدر الصحيح هو AuthState.uid.
        final uidNow = Platform.isWindows ? AuthState.uid.value : (currentUser?.uid ?? '');
        SharedPreferences.getInstance().then((p) async {
          if (uidNow.trim().isEmpty) {
            await p.remove('last_uid');
          } else {
            await p.setString('last_uid', uidNow.trim());
          }
        }).catchError((_) {});
      }

      // بدون إنترنت إطلاقًا: التطبيق يفتح على المحتوى المُنزَّل فقط ولا يحاول
      // فتح شاشات تحتاج الشبكة. وضع الأوفلاين يرجع تلقائيًا عند عودة الاتصال.
      final isOffline = ConnectivityService.instance.offline.value;
      if (isOffline && state.matchedLocation != '/offline' && !state.matchedLocation.startsWith('/downloads/play')) {
        // انقطع الإنترنت (أثناء الاستخدام أو عند الفتح): نروح للتحميلات تلقائيًا.
        // نستثني شاشات اللقاء المباشر حتى لا نطرد المستخدم من جلسة جارية.
        final loc = state.matchedLocation;
        final inLive = loc.contains('meeting') || loc.contains('room');
        if (!inLive) return '/offline';
      }

      // على ويندوز Firebase مش بيجهز أبدًا (مفيش تنفيذ أصلي)، فمانستناهوش:
      // لو استنينا، كل مسار محمي كان بيترمي على /login ونعمل حلقة /offline ⇄ /login.
      if (!firebaseReady && !Platform.isWindows) {
        // Do not force protected screens while Firebase is still starting.
        // The splash hands off to login quickly instead of hanging forever.
        if (state.matchedLocation == '/') return null;
        if (!loggingInRoutes.contains(state.matchedLocation)) return '/login';
        return null;
      }

      // Email verification is disabled: never force users to the verify screen.
      if (state.matchedLocation == '/verify-email') {
        return loggedIn ? '/home' : '/login';
      }

      // على ويندوز: مسارات الموبايل اللي ليها بديل سطح مكتب بنحوّلها للبديل،
      // عشان أزرار القائمة الجانبية تفتح شاشات شغالة بدل شاشات Firestore فاضية.
      if (Platform.isWindows && loggedIn) {
        final loc = state.matchedLocation;
        final map = <String, String>{
          '/account': '/desktop-account',
          '/favorites': '/desktop-favorites',
          '/certificates': '/desktop-certificates',
          '/notifications': '/desktop-notifications',
          '/groups': '/desktop-groups',
          '/my-courses': '/home',
          '/mufhems': '/desktop-mufhems',
          '/requests/mine': '/desktop-istifhams',
          '/requests/browse': '/desktop-browse-requests',
          '/offers/mine': '/desktop-offers',
          '/portfolio': '/desktop-portfolio',
          '/portfolio/mine': '/desktop-my-works',
          '/downloads': '/desktop-downloads',
          '/change-password': '/desktop-change-password',
          '/delete-account': '/desktop-delete-account',
          '/support-chat': '/desktop-support',
          '/account-security': '/desktop-account',
          '/identity-verification': '/desktop-unsupported',
          '/verify-phone': '/desktop-unsupported',
          '/admin': '/desktop-unsupported',
          '/admin-control': '/desktop-unsupported',
        };
        final target = map[loc];
        if (target != null) return target;
        if (loc.startsWith('/course/') && loc.contains('/lesson/')) {
          final parts = loc.split('/');
          // /course/<id>/lesson/<lid>
          if (parts.length >= 6) return '/desktop-lesson/${parts[2]}/${parts[4]}';
        }
        if (loc.startsWith('/course/')) {
          final parts = loc.split('/');
          if (parts.length >= 3 && parts[2].isNotEmpty) return '/desktop-course/${parts[2]}';
        }
        if (loc.startsWith('/group/')) {
          final parts = loc.split('/');
          if (parts.length >= 3 && parts[2].isNotEmpty) return '/desktop-group/${parts[2]}';
        }
        if (loc.startsWith('/requests/') && !loc.startsWith('/requests/mine') && !loc.startsWith('/requests/browse')) {
          final parts = loc.split('/');
          if (parts.length >= 3 && parts[2].isNotEmpty) return '/desktop-istifham/${parts[2]}';
        }
      }

      if (loggedIn && ['/login', '/signup', '/forgot-password', '/'].contains(state.matchedLocation)) {
        return '/home';
      }

      if (!loggedIn && !loggingInRoutes.contains(state.matchedLocation)) {
        return '/login';
      }
      return null;
    },
    routes: [
      // ===== صفحات المفهمين والمستفهمين (القائمة الجانبية) =====
      GoRoute(path: '/requests/browse', builder: (context, state) => const BrowseRequestsScreen()),
      GoRoute(path: '/requests/mine', builder: (context, state) => const MyRequestsScreen()),
      GoRoute(path: '/requests/new', builder: (context, state) => const CreateRequestScreen()),
      GoRoute(path: '/requests/:id', builder: (context, state) => RequestDetailScreen(requestId: state.pathParameters['id']!)),
      GoRoute(path: '/requests/:id/offer', builder: (context, state) => MakeOfferScreen(requestId: state.pathParameters['id']!)),
      GoRoute(path: '/offers/mine', builder: (context, state) => const MyOffersScreen()),
      GoRoute(path: '/mufhems', builder: (context, state) => const MufhemsScreen()),
      GoRoute(path: '/mufhems/:id', builder: (context, state) => MufhemProfileScreen(mufhemId: state.pathParameters['id']!)),
      GoRoute(path: '/device-locked', builder: (context, state) => const DeviceLockedScreen()),
      // W-38: نفس الشاشة بالمسار اللي في الخطة.
      GoRoute(path: '/desktop-device-locked', builder: (context, state) => const DeviceLockedScreen()),
      GoRoute(path: '/portfolio', builder: (context, state) => const PortfolioScreen()),
      GoRoute(path: '/portfolio/new', builder: (context, state) => const AddWorkScreen()),
      // «أعمالي» و«تعديل» لازم يتعرّفوا قبل /portfolio/:id عشان المسار الصح يتطابق.
      GoRoute(path: '/portfolio/mine', builder: (context, state) => const MyWorksScreen()),
      GoRoute(path: '/portfolio/:id/edit', builder: (context, state) => AddWorkScreen(editId: state.pathParameters['id']!)),
      GoRoute(path: '/portfolio/:id', builder: (context, state) => PortfolioDetailScreen(workId: state.pathParameters['id']!)),
      // «كورساتي»: شاشة الكورسات (أنشأتها / اشتريتها / الجميع) كمسار مستقل للإشعارات.
      GoRoute(path: '/my-courses', builder: (context, state) => const CoursesHubTab()),
      GoRoute(path: '/groups', builder: (context, state) => const GroupsTab()),
      GoRoute(path: '/account', builder: (context, state) => Scaffold(appBar: AppBar(title: const Text('حسابي')), body: const AccountTab())),
      GoRoute(path: '/favorites', builder: (context, state) => const FavoritesTab()),
      GoRoute(path: '/certificates', builder: (context, state) => const CertificatesScreen()),
      GoRoute(path: '/downloads', builder: (context, state) => const DownloadsScreen()),
      GoRoute(path: '/offline', builder: (context, state) => const OfflineScreen()),
      GoRoute(
        path: '/downloads/play',
        // W-69/W-40: على ويندوز بنشغّل الملف المحلي بمشغل media_kit (video_player
        // مالوش تنفيذ هناك)، وعلى الموبايل نفس الشاشة القديمة.
        builder: (context, state) => Platform.isWindows
            ? DesktopLocalVideoScreen(
                title: state.uri.queryParameters['title'] ?? 'فيديو',
                filePath: state.uri.queryParameters['path'] ?? '',
              )
            : LocalVideoScreen(
                title: state.uri.queryParameters['title'] ?? 'فيديو',
                filePath: state.uri.queryParameters['path'] ?? '',
              ),
      ),
      GoRoute(path: '/course/:courseId/quiz/:qid', builder: (context, state) => CourseQuizScreen(courseId: state.pathParameters['courseId']!, quizId: state.pathParameters['qid']!)),
      GoRoute(
        path: '/course/:courseId/file/:fid',
        builder: (context, state) => GroupPdfScreen(
          courseId: state.pathParameters['courseId']!,
          fileId: state.pathParameters['fid']!,
          title: state.uri.queryParameters['title'] ?? 'ملف',
          canDownload: state.uri.queryParameters['dl'] == '1',
        ),
      ),
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(path: '/courses/new', builder: (context, state) => const CreateCourseScreen()),
      GoRoute(path: '/signup', builder: (context, state) => const SignupScreen()),
      GoRoute(path: '/forgot-password', builder: (context, state) => const ForgotPasswordScreen()),
      GoRoute(path: '/verify-email', builder: (context, state) => const VerifyEmailScreen()),
      GoRoute(path: '/home', builder: (context, state) => const HomeShell()),
      GoRoute(
        path: '/course/:courseId',
        builder: (context, state) => CourseDetailScreen(
          courseId: state.pathParameters['courseId']!,
          initialLessonNumber: int.tryParse(state.uri.queryParameters['lesson'] ?? '') ?? 1,
        ),
      ),
      GoRoute(path: '/notifications', builder: (context, state) => const NotificationsTab()),
      GoRoute(path: '/messages', builder: (context, state) => const MessagesScreen()),
      GoRoute(path: '/desktop-teaching-courses', builder: (context, state) => const DesktopTeachingCoursesScreen()),
      GoRoute(path: '/desktop-messages', builder: (context, state) => DesktopDirectMessagesScreen(initialChatId: state.uri.queryParameters['chat'] ?? '')),
      GoRoute(path: '/desktop-course-new', builder: (context, state) => const DesktopCourseCreateScreen()),
      GoRoute(
        path: '/desktop-pdf/:courseId/:fileId',
        builder: (context, state) => DesktopPdfScreen(
          courseId: state.pathParameters['courseId']!,
          fileId: state.pathParameters['fileId']!,
          title: (state.uri.queryParameters['title'] ?? 'ملف الكورس').toString(),
        ),
      ),
      // DSK-13: قوايم عمليات الدفع والسحب على سطح المكتب.
      // الدفع (باي موب): شاشة واحدة لكل الخدمات.
      GoRoute(
        path: '/desktop-checkout',
        builder: (context, state) => DesktopCheckoutScreen(
          kind: state.uri.queryParameters['kind'] ?? 'course',
          id: state.uri.queryParameters['id'] ?? '',
          title: state.uri.queryParameters['title'] ?? '',
        ),
      ),
      // قرار محمد النهائي: مفيش محفظة على سطح المكتب — /desktop-wallet بيروح
      // على «مدفوعاتي».
      GoRoute(path: '/desktop-wallet', redirect: (context, state) => '/desktop-account-payments'),
      GoRoute(path: '/desktop-wallet-topup', redirect: (context, state) => '/desktop-account-payments'),
      GoRoute(path: '/desktop-account-payments', builder: (context, state) => const DesktopAccountPaymentsScreen()),
      GoRoute(path: '/desktop-account-withdrawals', builder: (context, state) => const DesktopAccountWithdrawalsScreen()),
      // أندرويد: المحفظة والشحن (باي موب) + الدفتر والشكاوى.
      // المحفظة اتشالت: أي لينك قديم على /wallet بيروح «مدفوعاتي».
      GoRoute(path: '/wallet', redirect: (context, state) => '/account/payments'),
      GoRoute(path: '/wallet/topup', redirect: (context, state) => '/account/payments'),
      GoRoute(path: '/wallet-topup', redirect: (context, state) => '/account/payments'),
      GoRoute(path: '/account/payments', builder: (context, state) => const AccountPaymentsScreen()),
      GoRoute(path: '/account/withdrawals', builder: (context, state) => const AccountWithdrawalsScreen()),
      GoRoute(path: '/account/complaints', builder: (context, state) => const MyComplaintsScreen()),
      // A-09: نفس الشاشتين بأسماء المسارات اللي في المرجع (روابط قديمة/خارجية).
      GoRoute(path: '/my-payments', builder: (context, state) => const AccountPaymentsScreen()),
      GoRoute(path: '/my-withdrawals', builder: (context, state) => const AccountWithdrawalsScreen()),
      GoRoute(path: '/desktop-admin', builder: (context, state) => const DesktopAdminScreen()),
      GoRoute(path: '/desktop-identity', builder: (context, state) => const DesktopIdentityScreen()),
      GoRoute(path: '/admin', builder: (context, state) => const AdminDashboardScreen()),
      GoRoute(path: '/admin-control', builder: (context, state) => const AdminControlCenterScreen()),
      GoRoute(path: '/admin-contact', builder: (context, state) => const AdminContactScreen()),
      GoRoute(path: '/meeting/:requestId', builder: (context, state) => MeetingScreen(requestId: state.pathParameters['requestId']!)),
      // المجموعات: كل المحتوى والاجتماعات تُفتح داخل التطبيق
      GoRoute(path: '/group/:gid', builder: (context, state) => GroupDetailScreen(groupId: state.pathParameters['gid']!)),
      GoRoute(path: '/group/:gid/session/:sid', builder: (context, state) => GroupSessionScreen(groupId: state.pathParameters['gid']!, sessionId: state.pathParameters['sid']!)),
      GoRoute(path: '/group/:gid/pdf/:fid', builder: (context, state) => GroupPdfScreen(groupId: state.pathParameters['gid']!, fileId: state.pathParameters['fid']!, title: state.uri.queryParameters['title'] ?? 'ملف PDF')),
      GoRoute(path: '/group/:gid/video/:vid', builder: (context, state) => GroupVideoScreen(groupId: state.pathParameters['gid']!, kind: state.uri.queryParameters['kind'] ?? 'videos', itemId: state.pathParameters['vid']!, title: state.uri.queryParameters['title'] ?? 'فيديو')),
      GoRoute(path: '/group/:gid/quiz-new', builder: (context, state) => CreateQuizScreen(groupId: state.pathParameters['gid']!)),
      GoRoute(path: '/group/:gid/quiz/:qid', builder: (context, state) => GroupQuizScreen(groupId: state.pathParameters['gid']!, quizId: state.pathParameters['qid']!)),
      GoRoute(path: '/admin/recordings', builder: (context, state) => const LectureRecordingsScreen()),
      GoRoute(path: '/group-video-session/:rid', builder: (context, state) => GroupVideoScreen(groupId: '', kind: 'session', itemId: state.pathParameters['rid']!, title: 'تسجيل جلسة استفهام')),
      GoRoute(path: '/admin/recordings/:rid', builder: (context, state) => AdminRecordingPlayerScreen(recordingId: state.pathParameters['rid']!, title: state.uri.queryParameters['title'] ?? 'تسجيل')),
      GoRoute(path: '/delete-account', builder: (context, state) => const DeleteAccountScreen()),
      GoRoute(path: '/account-locked', builder: (context, state) => const AccountLockedScreen()),
      GoRoute(path: '/change-password', builder: (context, state) => const ChangePasswordScreen()),
      GoRoute(path: '/verify-phone', builder: (context, state) => const VerifyPhoneScreen()),
      GoRoute(path: '/account-security', builder: (context, state) => const AccountSecurityScreen()),
      GoRoute(path: '/identity-verification', builder: (context, state) => const IdentityVerificationScreen()),
      GoRoute(path: '/group/:id/live-credit', builder: (context, state) => LiveSessionCreditScreen(groupId: state.pathParameters['id'] ?? '')),
      GoRoute(path: '/group/:id/subscription', builder: (context, state) => GroupSubscriptionScreen(groupId: state.pathParameters['id'] ?? '')),
      // AND-18: تفريغ مساحة المجموعة (المالك).
      GoRoute(path: '/group/:gid/space', builder: (context, state) => GroupSpaceScreen(groupId: state.pathParameters['gid'] ?? '')),
      GoRoute(path: '/support-chat', builder: (context, state) => const SupportChatScreen()),
      GoRoute(path: '/edit-owner-name', builder: (context, state) => EditOwnerNameScreen(currentName: (state.extra as String?) ?? '')),
      // شاشات سطح المكتب (ويندوز): بتقرا من دوال السيرفر بدل Firestore.
      GoRoute(
        path: '/desktop-course-admin/:courseId',
        builder: (context, state) => DesktopCourseAdminScreen(courseId: state.pathParameters['courseId']!),
      ),
      GoRoute(
        path: '/desktop-group-admin/:groupId',
        builder: (context, state) => DesktopGroupAdminScreen(groupId: state.pathParameters['groupId']!),
      ),
      GoRoute(
        path: '/desktop-my-works-upload',
        builder: (context, state) => const DesktopMyWorksUploadScreen(),
      ),
      GoRoute(
        path: '/desktop-works',
        builder: (context, state) => const DesktopWorksScreen(),
      ),
      GoRoute(
        path: '/desktop-work/:workId',
        builder: (context, state) => DesktopWorkScreen(workId: state.pathParameters['workId']!),
      ),
      GoRoute(
        path: '/desktop-mufhem/:mufhemId',
        builder: (context, state) => DesktopMufhemScreen(mufhemId: state.pathParameters['mufhemId']!),
      ),
      GoRoute(path: '/desktop-groups', builder: (context, state) => const DesktopGroupsScreen()),
      GoRoute(path: '/desktop-group-invites', builder: (context, state) => const DesktopGroupInvitesScreen()),
      GoRoute(
        path: '/desktop-group-quizzes/:groupId',
        builder: (context, state) => DesktopGroupQuizzesScreen(
          groupId: state.pathParameters['groupId']!,
          groupName: (state.uri.queryParameters['name'] ?? '').toString(),
        ),
      ),
      GoRoute(path: '/desktop-istifhams', builder: (context, state) => const DesktopIstifhamsScreen()),
      GoRoute(path: '/desktop-mufhems', builder: (context, state) => const DesktopMufhemsScreen()),
      GoRoute(path: '/desktop-portfolio', builder: (context, state) => const DesktopPortfolioScreen()),
      GoRoute(path: '/desktop-my-works', builder: (context, state) => const DesktopMyWorksScreen()),
      GoRoute(path: '/desktop-offers', builder: (context, state) => const DesktopOffersScreen()),
      GoRoute(path: '/desktop-browse-requests', builder: (context, state) => const DesktopBrowseRequestsScreen()),
      GoRoute(path: '/desktop-downloads', builder: (context, state) => const DesktopDownloadsScreen()),
      GoRoute(
        path: '/desktop-recording/:sessionId',
        builder: (context, state) => DesktopRecordingScreen(
          sessionId: state.pathParameters['sessionId']!,
          title: (state.uri.queryParameters['title'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/desktop-group-video/:groupId/:videoId',
        builder: (context, state) => DesktopLessonScreen(
          courseId: state.pathParameters['groupId']!,
          lessonId: state.pathParameters['videoId']!,
          kind: 'group',
        ),
      ),
      GoRoute(
        path: '/desktop-group/:groupId',
        builder: (context, state) => DesktopGroupScreen(groupId: state.pathParameters['groupId']!),
      ),
      // W-16: اشتراك المجموعة ورصيد الجلسات المباشرة من ويندوز.
      GoRoute(
        path: '/desktop-group-subscription/:groupId',
        builder: (context, state) => DesktopGroupSubscriptionScreen(groupId: state.pathParameters['groupId']!),
      ),
      GoRoute(
        path: '/desktop-session-credits/:groupId',
        builder: (context, state) => DesktopSessionCreditScreen(groupId: state.pathParameters['groupId']!),
      ),
      GoRoute(
        path: '/desktop-istifham/:istifhamId',
        builder: (context, state) => DesktopIstifhamScreen(istifhamId: state.pathParameters['istifhamId']!),
      ),
      GoRoute(
        path: '/desktop-unsupported',
        builder: (context, state) => const DesktopUnsupportedScreen(webPath: '/'),
      ),
      GoRoute(path: '/desktop-change-password', builder: (context, state) => const DesktopChangePasswordScreen()),
      GoRoute(path: '/desktop-delete-account', builder: (context, state) => const DesktopDeleteAccountScreen()),
      GoRoute(path: '/desktop-support', builder: (context, state) => const DesktopSupportScreen()),
      GoRoute(path: '/desktop-notifications', builder: (context, state) => const DesktopNotificationsScreen()),
      GoRoute(path: '/desktop-favorites', builder: (context, state) => const DesktopFavoritesScreen()),
      GoRoute(path: '/desktop-certificates', builder: (context, state) => const DesktopCertificatesScreen()),
      GoRoute(path: '/desktop-account', builder: (context, state) => const DesktopAccountScreen()),
      GoRoute(
        path: '/desktop-course/:courseId',
        builder: (context, state) => DesktopCourseScreen(courseId: state.pathParameters['courseId']!),
      ),
      GoRoute(path: '/desktop-messages', builder: (context, state) => const DesktopMessagesScreen()),
      GoRoute(
        path: '/desktop-messages/:ticketId',
        builder: (context, state) => DesktopTicketScreen(ticketId: state.pathParameters['ticketId']!),
      ),
      GoRoute(path: '/desktop-istifham-new', builder: (context, state) => const DesktopNewIstifhamScreen()),
      GoRoute(
        path: '/desktop-istifham-offer/:requestId',
        builder: (context, state) => DesktopMakeOfferScreen(
          requestId: state.pathParameters['requestId']!,
          requestTitle: state.uri.queryParameters['title'] ?? '',
        ),
      ),
      GoRoute(
        path: '/desktop-quiz/:courseId/:quizId',
        builder: (context, state) => DesktopQuizScreen(
          courseId: state.pathParameters['courseId']!,
          quizId: state.pathParameters['quizId']!,
        ),
      ),
      GoRoute(
        path: '/desktop-lesson/:courseId/:lessonId',
        builder: (context, state) => DesktopLessonScreen(
          courseId: state.pathParameters['courseId']!,
          lessonId: state.pathParameters['lessonId']!,
        ),
      ),
      GoRoute(
        path: '/course/:courseId/lesson/:lessonId',
        builder: (context, state) => LessonPlayerScreen(
          courseId: state.pathParameters['courseId']!,
          lessonId: state.pathParameters['lessonId']!,
        ),
      ),
    ],
  );
}
