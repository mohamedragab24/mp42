import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/api_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../models/course.dart';
import '../models/user_profile.dart';
import '../services/firestore_service.dart';
import '../widgets/identity_gate.dart';
import '../widgets/ratings_section.dart';

/// حالة الكورس من reviewStatus (الحقل الحاكم) مع fallback للحقل القديم status.
String _courseState(Map<String, dynamic> d) {
  final s = (d['reviewStatus'] ?? d['status'] ?? '').toString().trim();
  return s.isEmpty ? 'pending' : s;
}

String _courseLabel(String s) => switch (s) {
      'published' => 'منشور',
      'pending' => 'قيد المراجعة',
      'draft' => 'مسودة',
      'rejected' => 'مرفوض',
      'stopped' => 'موقوف',
      _ => s,
    };

IconData _courseIcon(String s) => switch (s) {
      'published' => Icons.check_circle,
      'rejected' => Icons.cancel,
      'stopped' => Icons.pause_circle,
      'draft' => Icons.edit_note,
      _ => Icons.hourglass_top,
    };

class InstructorDashboardScreen extends StatefulWidget {
  final UserProfile profile;
  const InstructorDashboardScreen({super.key, required this.profile});

  @override
  State<InstructorDashboardScreen> createState() => _InstructorDashboardScreenState();
}

class _InstructorDashboardScreenState extends State<InstructorDashboardScreen> {
  /// «كورسات أنشأتها» من السيرفر (listInstructorCourses) — مش كل الكورسات.
  late Future<List<Course>> _myCourses;

  /// A-12: أرباح المفهم — المحجوز والمتاح من getMyEarnings (السيرفر بيحسبها).
  num? _held;
  num? _available;
  bool _earningsBusy = true;

  @override
  void initState() {
    super.initState();
    _myCourses = FirestoreService()
        .getMyInstructorCourses(FirebaseAuth.instance.currentUser?.uid ?? '');
    _loadEarnings();
  }

  Future<void> _loadEarnings() async {
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getMyEarnings')
          .call<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _held = (r.data['held'] as num?) ?? 0;
        _available = (r.data['available'] as num?) ?? 0;
        _earningsBusy = false;
      });
    } catch (_) {
      if (mounted) setState(() => _earningsBusy = false);
    }
  }

  String _money(num? v) => '${((v ?? 0) * 100).round() / 100} م.ج';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('لوحة التحكم')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        // A-12: المحجوز (مستحق بعد فترة الاسترداد) والمتاح للسحب.
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(children: [
                  const Text('محجوز', style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(_earningsBusy ? '...' : _money(_held), style: const TextStyle(fontWeight: FontWeight.w900)),
                ]),
                Column(children: [
                  const Text('متاح', style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(_earningsBusy ? '...' : _money(_available), style: const TextStyle(fontWeight: FontWeight.w900)),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.add)),
            title: const Text('نشر كورس جديد', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('الكورس يذهب للمراجعة قبل نشره للطلاب'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () async {
              if (!await ensureIdentityVerified(context, what: 'ترفع كورس')) return;
              if (context.mounted) context.push('/courses/new');
            },
          ),
        ),
        const SizedBox(height: 8),
        RatingsSection(mufhemId: widget.profile.uid, title: 'تقييمات المستفهمين'),
        const SizedBox(height: 16),
        const Text('كورساتي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        FutureBuilder<List<Course>>(
          future: _myCourses,
          builder: (context, snap) {
            // خطأ في التحميل مايخليش الشاشة تلف للأبد (كانت بتفضل spinner لو الـfuture رمى).
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(20),
                child: Text('تعذر تحميل كورساتك: ${snap.error}', textAlign: TextAlign.center),
              );
            }
            if (!snap.hasData) {
              return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
            }
            final courses = snap.data!;
            if (courses.isEmpty) {
              return const Padding(padding: EdgeInsets.all(20), child: Text('لم تنشر أي كورسات بعد.', textAlign: TextAlign.center));
            }
            return Column(
              children: courses
                  .map((c) => Card(child: _CourseRow(courseId: c.id, data: c.raw, state: _courseState(c.raw))))
                  .toList(),
            );
          },
        ),
      ],
    ),
  );
}


/// صف كورس في لوحة المفهم: يعرض reviewStatus وبيسمح بوقف/استئناف البيع وإرسال
/// المسودة للمراجعة عبر نفس دوال السيرفر اللي الويب بيستخدمها.
class _CourseRow extends StatefulWidget {
  const _CourseRow({required this.courseId, required this.data, required this.state});

  final String courseId;
  final Map<String, dynamic> data;
  final String state;

  @override
  State<_CourseRow> createState() => _CourseRowState();
}

class _CourseRowState extends State<_CourseRow> {
  bool _busy = false;

  Future<void> _call(String name, Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(name).call(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(switch (name) {
        'stopSelling' => 'اتوقف بيع الكورس.',
        'resumeSelling' => 'رجع الكورس للبيع.',
        _ => 'اترسل الكورس للمراجعة.',
      })));
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'تعذّر تنفيذ الطلب')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذّر تنفيذ الطلب')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final canStop = state == 'published';
    final canResume = state == 'stopped';
    final canSubmit = state == 'draft' || state == 'rejected';
    return ListTile(
      title: Text((widget.data['title'] ?? 'بدون عنوان').toString()),
      subtitle: Text(_courseLabel(state)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (canSubmit)
          TextButton(
            onPressed: _busy ? null : () => _call('submitForReview', {'kind': 'course', 'id': widget.courseId}),
            child: const Text('إرسال للمراجعة'),
          ),
        if (canStop || canResume)
          TextButton(
            onPressed: _busy ? null : () => _call(canStop ? 'stopSelling' : 'resumeSelling', {'id': widget.courseId}),
            child: Text(canStop ? 'وقف البيع' : 'استئناف'),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else
          Icon(_courseIcon(state)),
      ]),
    );
  }
}
