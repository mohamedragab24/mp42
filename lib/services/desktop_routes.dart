// توجيه الإشعارات على سطح المكتب.
// السيرفر بيبعت مستند إشعار فيه link/type/refId/refType/data، والويب بيفتح الوجهة
// المناسبة. هنا بنعمل نفس الاستنتاج لكن بمسارات ويندوز (/desktop-*).
import 'notification_router.dart';

String? desktopRouteForNotification(Map<String, dynamic> raw) {
  String s(String k) => (raw[k] ?? '').toString().trim();
  final type = s('type').toLowerCase();
  final data = raw['data'] is Map ? Map<String, dynamic>.from(raw['data'] as Map) : const <String, dynamic>{};
  String d(String k) => (data[k] ?? '').toString().trim();

  final courseId = s('courseId').isNotEmpty ? s('courseId') : d('courseId');
  final requestId = s('requestId').isNotEmpty ? s('requestId') : d('requestId');
  final groupId = s('groupId').isNotEmpty ? s('groupId') : d('groupId');
  final refId = s('refId');
  final refType = s('refType').toLowerCase();

  // 1) لينك صريح من السيرفر: بنحوّله لمسار سطح المكتب لو له بديل.
  final link = s('link').isNotEmpty ? s('link') : (s('deeplink').isNotEmpty ? s('deeplink') : s('url'));
  if (link.isNotEmpty) {
    final mapped = _fromLink(link);
    if (mapped != null) return mapped;
  }

  // 2) استنتاج من النوع (نفس قواعد الويب).
  if (type.startsWith('session_') || type.startsWith('offer_') || type.startsWith('istifham_')) {
    final id = requestId.isNotEmpty ? requestId : (refType == 'istifham' ? refId : refId);
    return id.isEmpty ? '/desktop-istifhams' : '/desktop-istifham/$id';
  }
  if (type.startsWith('purchase_completed') || type.startsWith('course_')) {
    return courseId.isEmpty ? '/home' : '/desktop-course/$courseId';
  }
  if (type.startsWith('group_')) {
    return groupId.isEmpty ? '/desktop-groups' : '/desktop-group/$groupId';
  }
  if (type.startsWith('verification_') || type.startsWith('account_')) return '/desktop-account';
  if (type == 'admin_warning') return '/desktop-support';
  if (type.startsWith('wallet_') || type.startsWith('refund_')) return '/desktop-account-payments';
  if (type == 'certificate_issued') return '/desktop-certificates';
  if (type == 'quiz_graded') {
    if (courseId.isNotEmpty) return '/desktop-course/$courseId';
    return '/home';
  }

  // 3) احتياطي: نفس منطق الموبايل (بيغطي refType/refId والحالات القديمة).
  final payload = <String, dynamic>{
    'link': link,
    'type': type,
    'refId': refId,
    'refType': refType,
    ...data,
  };
  for (final e in raw.entries) {
    payload.putIfAbsent(e.key.toString(), () => e.value);
  }
  return desktopRouteFor(NotificationRouter.routeFor(payload));
}

/// روابط السيرفر (قد تكون مسارات ويب أو deeplinks) → مسار سطح مكتب.
String? _fromLink(String link) {
  final raw = link.trim();
  if (raw.isEmpty) return null;
  // fahmny://meeting/{id} = اجتماع استفهام.
  final meeting = RegExp(r'(?:fahmny://)?meeting/([^/?#]+)').firstMatch(raw);
  if (meeting != null) return '/desktop-istifham/${meeting.group(1)}';
  final uri = Uri.tryParse(raw);
  final path = (uri != null && uri.hasScheme) ? uri.path : raw;
  return desktopRouteFor(path);
}

/// مسار موبايل/ويب → مسار سطح مكتب. null = مفيش بديل على ويندوز.
String? desktopRouteFor(String? mobileRoute) {
  final r = (mobileRoute ?? '').trim();
  if (r.isEmpty) return null;
  final uri = Uri.tryParse(r);
  final path = (uri != null && uri.hasScheme) ? uri.path : r;

  String withId(String prefix, String desktopPrefix) =>
      '$desktopPrefix/${Uri.encodeComponent(path.substring(prefix.length))}';

  const exact = <String, String>{
    '/notifications': '/desktop-notifications',
    '/certificates': '/desktop-certificates',
    '/favorites': '/desktop-favorites',
    '/downloads': '/desktop-downloads',
    '/account': '/desktop-account',
    '/profile': '/desktop-account',
    '/account-security': '/desktop-account',
    '/my-courses': '/home',
    '/courses': '/home',
    '/groups': '/desktop-groups',
    '/mufhems': '/desktop-mufhems',
    '/teachers': '/desktop-mufhems',
    '/portfolio': '/desktop-portfolio',
    '/portfolio/mine': '/desktop-my-works',
    '/offers/mine': '/desktop-offers',
    '/offers': '/desktop-offers',
    '/requests/mine': '/desktop-istifhams',
    '/requests/browse': '/desktop-browse-requests',
    '/browse': '/desktop-browse-requests',
    '/support-chat': '/desktop-support',
    '/support': '/desktop-support',
    '/messages': '/desktop-messages',
  };
  final hit = exact[path];
  if (hit != null) return hit;

  if (path.startsWith('/courses/')) return withId('/courses/', '/desktop-course');
  if (path.startsWith('/course/')) {
    final rest = path.substring('/course/'.length).split('/');
    if (rest.isNotEmpty && rest.first.isNotEmpty) {
      return '/desktop-course/${Uri.encodeComponent(rest.first)}';
    }
  }
  if (path.startsWith('/group/')) return withId('/group/', '/desktop-group');
  if (path.startsWith('/groups/')) return withId('/groups/', '/desktop-group');
  if (path.startsWith('/requests/')) return withId('/requests/', '/desktop-istifham');
  if (path.startsWith('/portfolio/')) return withId('/portfolio/', '/desktop-work');
  if (path.startsWith('/mufhems/')) return withId('/mufhems/', '/desktop-mufhem');
  if (path.startsWith('/teachers/')) return withId('/teachers/', '/desktop-mufhem');
  if (path == '/wallet' || path.startsWith('/wallet/')) return '/desktop-account-payments';
  return null;
}
