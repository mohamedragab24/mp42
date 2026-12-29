// أفعال سطح المكتب: كل زر تنفيذ في تطبيق الموبايل بيتم عن طريق دالة سيرفر (onCall).
// ويندوز مالوش Firebase Auth/Firestore، فبنستدعي نفس الدوال من جسر /api/fn بتوكن
// جلسة REST — بنفس الاسم ونفس الحمولة اللي الموبايل بيبعتها بالحرف، عشان السلوك
// يفضل واحد والفرق يبقى في الشكل بس.
import 'desktop_api_service.dart';

class DesktopActionsService {
  DesktopActionsService._();
  static final DesktopActionsService instance = DesktopActionsService._();

  final DesktopApiService _api = DesktopApiService();

  Future<Map<String, dynamic>> call(String name, [Map<String, dynamic> data = const {}]) =>
      _api.call(name, data);

  // ------------------------------ الشراء ------------------------------

  /// شراء كورس. [paymentMethod] = balance (المحفظة) أو طريقة دفع خارجية بكودها
  /// (vodafone_cash / instapay / ...) وساعتها لازم [phone] يكون رقم الحساب المدفوع منه.
  /// المحفظة اتشالت بالكامل كوسيلة دفع (قرار محمد)، فمفيش `balance` هنا:
  /// لازم طريقة دفع خارجية بكودها (vodafone_cash / instapay / ...).
  Future<Map<String, dynamic>> purchaseCourse(
    String courseId, {
    String paymentMethod = '',
    String phone = '',
  }) =>
      call('purchaseCourse', {
        'courseId': courseId,
        if (paymentMethod.trim().isNotEmpty) 'paymentMethod': paymentMethod.trim(),
        if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        'source': 'app',
      });

  /// الكورسات اللي الحساب شاريها ووصوله ساري — نفس مصدر «كورساتي» في الموبايل.
  Future<Set<String>> purchasedCourseIds() async {
    final d = await call('getMyPurchasedCourseIds');
    final raw = d['courseIds'];
    if (raw is! List) return <String>{};
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
  }

  // ------------------------------ الاختبارات ------------------------------

  Future<Map<String, dynamic>> courseQuizzes(String courseId) =>
      call('getCourseQuizzes', {'courseId': courseId});

  Future<Map<String, dynamic>> submitCourseQuiz({
    required String courseId,
    required String quizId,
    required List<dynamic> answers,
  }) =>
      call('submitCourseQuiz', {'courseId': courseId, 'quizId': quizId, 'answers': answers});

  // ------------------------------ ملفات الكورس ------------------------------

  Future<Map<String, dynamic>> courseFiles(String courseId) =>
      call('listCourseFiles', {'courseId': courseId});

  /// رابط مشاهدة مؤقت لملف + بيانات العلامة المائية.
  Future<Map<String, dynamic>> courseFileUrl({required String courseId, required String fileId}) =>
      call('getCourseFileUrl', {'courseId': courseId, 'fileId': fileId});

  // ------------------------------ التقييمات ------------------------------

  Future<Map<String, dynamic>> ratings({String courseId = '', String mufhemId = ''}) =>
      call('getRatings', {
        if (courseId.isNotEmpty) 'courseId': courseId,
        if (mufhemId.isNotEmpty) 'mufhemId': mufhemId,
      });

  Future<Map<String, dynamic>> myRatingStatus({
    required String kind,
    String courseId = '',
    String istifhamId = '',
  }) =>
      call('getMyRatingStatus', {
        'kind': kind,
        if (courseId.isNotEmpty) 'courseId': courseId,
        if (istifhamId.isNotEmpty) 'requestId': istifhamId,
      });

  Future<void> submitRating({
    required String kind,
    String courseId = '',
    String istifhamId = '',
    int qualityStars = 0,
    int mufhemStars = 0,
    String qualityComment = '',
    String mufhemComment = '',
    bool hideName = false,
  }) =>
      call('submitRating', {
        if (courseId.isNotEmpty) 'courseId': courseId,
        if (istifhamId.isNotEmpty) 'istifhamId': istifhamId,
        if (qualityStars > 0) 'courseStars': qualityStars,
        if (mufhemStars > 0) 'mufhemStars': mufhemStars,
        if (qualityComment.trim().isNotEmpty) 'courseComment': qualityComment.trim(),
        if (mufhemComment.trim().isNotEmpty) 'mufhemComment': mufhemComment.trim(),
        if (hideName) 'hideName': true,
      });

  // ------------------------------ الشهادة والتقدم ------------------------------

  Future<Map<String, dynamic>> claimCertificate(String courseId) =>
      call('claimCertificate', {'courseId': courseId});

  Future<Map<String, dynamic>> reportLessonProgress({
    required String courseId,
    required String lessonId,
    bool completed = true,
  }) =>
      call('reportLessonProgress', {'courseId': courseId, 'lessonId': lessonId, 'completed': completed});

  /// تسجيل ثواني مشاهدة فعلية (دفعة ١..١٨٠ ثانية) — بيها بيتحسب التقدم
  /// بالدقايق (percentByMinutes / watchedSeconds) على السيرفر.
  /// السيرفر هو اللي بيحسب الوقت من `positionSeconds` + `playbackRate` +
  /// `playing`، والرد `{ok, watchedSeconds, percent}`. `seconds` فاضل للتوافق.
  Future<Map<String, dynamic>> reportWatchTime({
    required String courseId,
    required String lessonId,
    required int seconds,
    int positionSeconds = 0,
    double playbackRate = 1,
    String sessionId = '',
    bool playing = true,
  }) =>
      call('reportWatchTime', {
        'courseId': courseId,
        'lessonId': lessonId,
        'seconds': seconds,
        'positionSeconds': positionSeconds,
        'playbackRate': playbackRate,
        if (sessionId.isNotEmpty) 'sessionId': sessionId,
        'playing': playing,
      });

  // ------------------------------ الإشعارات ------------------------------

  Future<int> markNotificationsRead({List<String> ids = const []}) async {
    final d = await call('markNotificationsRead', {if (ids.isNotEmpty) 'ids': ids});
    return (d['marked'] is num) ? (d['marked'] as num).toInt() : 0;
  }
}
