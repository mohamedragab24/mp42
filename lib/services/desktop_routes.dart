// تحويل مسارات الموبايل لبدائلها على سطح المكتب.
// الإشعارات بترجّع مسار موبايل (NotificationRouter)، وويندوز شاشاته اسمها /desktop-*.
import 'notification_router.dart';

String? desktopRouteForNotification(Map<String, dynamic> raw) {
  String s(String k) => (raw[k] ?? '').toString().trim();
  // نفس ترتيب الأعمدة اللي الموبايل بيقراها.
  final payload = <String, dynamic>{
    'link': s('link'),
    'type': s('type'),
    'refId': s('refId'),
    'refType': s('refType'),
    if (raw['data'] is Map) ...Map<String, dynamic>.from(raw['data'] as Map),
  };
  for (final e in raw.entries) {
    payload.putIfAbsent(e.key.toString(), () => e.value);
  }
  final mobile = NotificationRouter.routeFor(payload);
  return desktopRouteFor(mobile);
}

/// مسار موبايل → مسار سطح مكتب. بيرجّع null لو مفيش بديل (الشاشة مش موجودة على ويندوز).
String? desktopRouteFor(String? mobileRoute) {
  final r = (mobileRoute ?? '').trim();
  if (r.isEmpty) return null;
  final uri = Uri.tryParse(r);
  final path = uri?.path ?? r;

  String withId(String prefix, String desktopPrefix) {
    final id = path.substring(prefix.length);
    return '$desktopPrefix/${Uri.encodeComponent(id)}';
  }

  if (path == '/notifications') return '/desktop-notifications';
  if (path == '/certificates') return '/desktop-certificates';
  if (path == '/favorites') return '/desktop-favorites';
  if (path == '/downloads') return '/desktop-downloads';
  if (path == '/account') return '/desktop-account';
  if (path == '/my-courses') return '/home';
  if (path == '/groups') return '/desktop-groups';
  if (path == '/mufhems') return '/desktop-mufhems';
  if (path == '/portfolio') return '/desktop-portfolio';
  if (path == '/portfolio/mine') return '/desktop-my-works';
  if (path == '/offers/mine') return '/desktop-offers';
  if (path == '/requests/mine') return '/desktop-istifhams';
  if (path == '/requests/browse') return '/desktop-browse-requests';
  if (path == '/support-chat') return '/desktop-support';
  if (path == '/admin' || path == '/admin-control') return '/desktop-unsupported';

  if (path.startsWith('/course/')) {
    final rest = path.substring('/course/'.length).split('/');
    if (rest.isNotEmpty && rest.first.isNotEmpty) {
      return '/desktop-course/${Uri.encodeComponent(rest.first)}';
    }
  }
  if (path.startsWith('/group/')) return withId('/group/', '/desktop-group');
  if (path.startsWith('/requests/')) return withId('/requests/', '/desktop-istifham');
  if (path.startsWith('/portfolio/')) return withId('/portfolio/', '/desktop-work');
  if (path.startsWith('/mufhems/')) return withId('/mufhems/', '/desktop-mufhem');
  if (path.startsWith('/verify-phone') || path.startsWith('/identity-verification')) {
    return '/desktop-unsupported';
  }
  // أي مسار تاني مالوش بديل على سطح المكتب.
  return null;
}
