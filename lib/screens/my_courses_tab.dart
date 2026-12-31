import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/smart_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../models/course.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';

class MyCoursesTab extends StatelessWidget {
  const MyCoursesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(body: Center(child: Text('يجب تسجيل الدخول أولاً')));
    }

    final service = FirestoreService();
    return Scaffold(
      appBar: AppBar(title: const Text('كورساتي'), centerTitle: true),
      body: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const TabBar(tabs: [Tab(text: 'كورساتي'), Tab(text: 'أنشأتها'), Tab(text: 'المفضلة')]),
            Expanded(
              child: TabBarView(
                children: [
                  PurchasedCoursesList(userId: user.uid, service: service),
                  CreatedCoursesList(userId: user.uid, service: service),
                  _FavoriteCourses(userId: user.uid, service: service),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PurchasedCoursesList extends StatelessWidget {
  final String userId;
  final FirestoreService service;
  const PurchasedCoursesList({super.key, required this.userId, required this.service});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<String>>(
      stream: service.watchMyCourseIds(userId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final ids = snapshot.data ?? <String>[];
        if (ids.isEmpty) return const _EmptyCourses();
        return FutureBuilder<List<Course>>(
          future: service.getCoursesByIds(ids),
          builder: (context, courseSnapshot) {
            if (courseSnapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final courses = courseSnapshot.data ?? <Course>[];
            if (courses.isEmpty) return const _EmptyCourses();
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: courses.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final course = courses[index];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push('/course/${course.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 180,
                          child: course.thumbnailUrl.isEmpty
                              ? Container(
                                  color: AppColors.emeraldLight,
                                  child: const Icon(Icons.menu_book, size: 60),
                                )
                              : SmartImage(
                                  course.thumbnailUrl,
                                  fit: BoxFit.cover,
                                  error: Container(
                                    color: AppColors.emeraldLight,
                                    child: const Icon(Icons.menu_book, size: 60),
                                  ),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      course.title,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      course.instructorName,
                                      style: const TextStyle(color: AppColors.muted),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '${course.lessonsCount} درس',
                                      style: const TextStyle(color: AppColors.muted),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.play_circle_outline),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _FavoriteCourses extends StatelessWidget {
  final String userId;
  final FirestoreService service;
  const _FavoriteCourses({required this.userId, required this.service});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<String>>(
      stream: service.watchFavoriteIds(userId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final ids = snapshot.data ?? <String>[];
        if (ids.isEmpty) return const Center(child: Text('لا توجد كورسات مفضلة بعد'));
        return FutureBuilder<List<Course>>(
          future: service.getCoursesByIds(ids),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final courses = snap.data ?? <Course>[];
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: courses.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final course = courses[i];
                return ListTile(
                  tileColor: Colors.white,
                  leading: SizedBox(
                    width: 64,
                    height: 48,
                    child: SmartImage(
                      course.thumbnailUrl,
                      fit: BoxFit.cover,
                      error: const Icon(Icons.menu_book),
                    ),
                  ),
                  title: Text(course.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(course.instructorName),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.push('/course/${course.id}'),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// «أنشأتها»: كورسات المستخدم اللي أنشأها هو — بكل الحالات (مسودة/قيد المراجعة/منشور)،
/// من `listInstructorCourses` على السيرفر (مفيش أي فلترة حالة في التطبيق).
class CreatedCoursesList extends StatefulWidget {
  final String userId;
  final FirestoreService service;
  const CreatedCoursesList({super.key, required this.userId, required this.service});

  @override
  State<CreatedCoursesList> createState() => _CreatedCoursesListState();
}

class _CreatedCoursesListState extends State<CreatedCoursesList> {
  late Future<List<Course>> _f = widget.service.getMyInstructorCourses(widget.userId);

  static String _state(Map<String, dynamic> d) {
    final s = (d['reviewStatus'] ?? d['status'] ?? '').toString().trim();
    return s.isEmpty ? 'pending' : s;
  }

  static String _label(String s) => switch (s) {
        'published' => 'منشور',
        'pending' => 'قيد المراجعة',
        'draft' => 'مسودة',
        'rejected' => 'مرفوض',
        'stopped' => 'موقوف',
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _f = widget.service.getMyInstructorCourses(widget.userId));
        await _f;
      },
      child: FutureBuilder<List<Course>>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('تعذر تحميل كورساتك: ${snap.error}', textAlign: TextAlign.center));
          }
          final courses = snap.data ?? const <Course>[];
          if (courses.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: const [
                SizedBox(height: 60),
                Icon(Icons.menu_book_outlined, size: 72, color: AppColors.muted),
                SizedBox(height: 16),
                Text('ما أنشأت أي كورس بعد', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                SizedBox(height: 8),
                Text('كورساتك هتظهر هنا بكل حالاتها: مسودة، قيد المراجعة، ومنشور', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: courses.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final c = courses[i];
              final st = _state(c.raw);
              return Card(
                child: ListTile(
                  leading: SizedBox(
                    width: 64,
                    height: 48,
                    child: SmartImage(c.thumbnailUrl, fit: BoxFit.cover, error: const Icon(Icons.menu_book)),
                  ),
                  title: Text(c.title.isEmpty ? 'كورس بدون عنوان' : c.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${_label(st)} · ${c.lessonsCount} درس'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => context.push('/course/${c.id}'),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _EmptyCourses extends StatelessWidget {
  const _EmptyCourses();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined, size: 72, color: AppColors.muted),
            const SizedBox(height: 16),
            const Text(
              'لم تشترِ أي كورس بعد',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'الكورسات التي تشتريها ستظهر هنا',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
