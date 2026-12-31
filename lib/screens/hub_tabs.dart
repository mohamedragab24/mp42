import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../hub/mufhems_screens.dart';
import '../hub/requests_screens.dart';
import '../models/course.dart';
import '../services/firestore_service.dart';
import '../widgets/course_card.dart';
import '../widgets/notifications_bell.dart';
import 'courses_tab.dart';
import 'my_courses_tab.dart';

/// «الكورسات»: كورسات أنشأتها / كورسات اشتريتها / جميع الكورسات.
class CoursesHubTab extends StatelessWidget {
  const CoursesHubTab({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text('يجب تسجيل الدخول أولاً')));
    final service = FirestoreService();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الكورسات'),
          centerTitle: true,
          actions: const [NotificationsBell()],
          bottom: const TabBar(tabs: [Tab(text: 'كورسات أنشأتها'), Tab(text: 'كورسات اشتريتها'), Tab(text: 'جميع الكورسات')]),
        ),
        body: TabBarView(children: [
          _CreatedCourses(uid: user.uid),
          PurchasedCoursesList(userId: user.uid, service: service),
          const CoursesTab(embedded: true),
        ]),
      ),
    );
  }
}

/// «كورسات أنشأتها» — من دالة السيرفر `listInstructorCourses`، **مش** قراءة
/// مباشرة لكوليكشن courses: القواعد المنشورة بتمنع الـlist من العميل، فالاستعلام
/// المباشر كان بيرجّع permission-denied ويظهر «تعذر تحميل كورساتك».
class _CreatedCourses extends StatefulWidget {
  final String uid;
  const _CreatedCourses({required this.uid});

  @override
  State<_CreatedCourses> createState() => _CreatedCoursesState();
}

class _CreatedCoursesState extends State<_CreatedCourses> {
  late Future<List<Course>> _f = FirestoreService().getMyInstructorCourses(widget.uid);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Course>>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          // تفاصيل الخطأ في وضع التطوير بس — للمستخدم رسالة قصيرة.
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                kDebugMode ? 'تعذر تحميل كورساتك\n${snap.error}' : 'تعذر تحميل كورساتك. اسحب للتحديث أو جرّب تاني.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final courses = snap.data ?? const <Course>[];
        return Column(children: [
          const Padding(padding: EdgeInsets.fromLTRB(18, 12, 18, 0), child: Align(alignment: Alignment.centerRight, child: AddCourseButton())),
          Expanded(
            child: courses.isEmpty
                ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('لم تنشئ أي كورس بعد.', textAlign: TextAlign.center)))
                : RefreshIndicator(
                    onRefresh: () async {
                      setState(() => _f = FirestoreService().getMyInstructorCourses(widget.uid));
                      await _f;
                    },
                    child: GridView.builder(
                      padding: const EdgeInsets.all(18),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 14, crossAxisSpacing: 14, childAspectRatio: .72),
                      itemCount: courses.length,
                      itemBuilder: (context, i) => CourseCard(course: courses[i], onTap: () => context.push('/course/${courses[i].id}')),
                    ),
                  ),
          ),
        ]);
      },
    );
  }
}

/// «الاستفهامات»: استفهامات طرحتها / جميع الاستفهامات (مع زر «طرح استفهام جديد»).
class IstifhamatHubTab extends StatelessWidget {
  const IstifhamatHubTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الاستفهامات'),
          centerTitle: true,
          actions: const [NotificationsBell()],
          bottom: const TabBar(tabs: [Tab(text: 'استفهامات طرحتها'), Tab(text: 'جميع الاستفهامات')]),
        ),
        body: const TabBarView(children: [
          MyRequestsScreen(embedded: true),
          BrowseRequestsScreen(embedded: true),
        ]),
      ),
    );
  }
}

/// «المفهمين»: المفهمين / أعمال المفهمين.
class MufhemsHubTab extends StatelessWidget {
  const MufhemsHubTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المفهمين'),
          centerTitle: true,
          actions: const [NotificationsBell()],
          bottom: const TabBar(tabs: [Tab(text: 'المفهمين'), Tab(text: 'أعمال المفهمين')]),
        ),
        body: const TabBarView(children: [
          MufhemsScreen(embedded: true),
          PortfolioScreen(embedded: true),
        ]),
      ),
    );
  }
}
