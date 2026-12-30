// شاشة الكورس على سطح المكتب: بتقرا من دالة السيرفر desktopCourse (مفيش Firestore
// على ويندوز) وبتعرض الدروس، والضغط على درس بيفتح المشغل.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../desktop/playback_policy_guard.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../widgets/course_validity.dart';
import '../../theme/app_theme.dart';
import 'desktop_course_actions.dart';

class DesktopCourseScreen extends StatefulWidget {
  const DesktopCourseScreen({super.key, required this.courseId});

  final String courseId;

  @override
  State<DesktopCourseScreen> createState() => _DesktopCourseScreenState();
}

class _DesktopCourseScreenState extends State<DesktopCourseScreen> {
  final _api = DesktopApiService();
  Map<String, dynamic>? _course;
  List<Map<String, dynamic>> _lessons = const [];
  bool _loading = true;
  String? _error;

  /// DSK-04: صلاحية الكورس من السيرفر (expiresAt / lifetime)، مش من Firestore.
  CourseAccess? _access;

  /// DSK-06: تقدم الطالب من getMyCourseProgress.
  Map<String, dynamic> _progress = const <String, dynamic>{};

  /// DSK-09: رفض التشغيل قبل أي طلب لملف الفيديو.
  PlaybackBlock? _blocked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.courseDetail(widget.courseId);
      final course = (data['course'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      final lessons = (data['lessons'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (!mounted) return;
      setState(() {
        _course = course;
        _lessons = lessons;
        _loading = false;
      });
      unawaited(_loadAccessAndProgress());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الكورس: $e';
        _loading = false;
      });
    }
  }

  /// DSK-09: الحارس بيتنفّذ مرة واحدة عند فتح الدرس، وقبل أي طلب لملف الفيديو.
  Future<void> _openLesson(String lessonId) async {
    final guard = await PlaybackPolicyGuard.check(kind: 'course', id: widget.courseId);
    if (!mounted) return;
    if (guard.isAllowed) {
      setState(() => _blocked = null);
      await context.push('/desktop-lesson/${widget.courseId}/$lessonId');
      return;
    }
    setState(() => _blocked = guard.block);
    if (guard.block == PlaybackBlock.androidOnly) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: DesktopRejectionScreen.androidOnlyCourse(),
          ),
        ),
      );
      if (mounted) setState(() => _blocked = null);
    }
  }

  /// DSK-04/DSK-06: الصلاحية والتقدم من السيرفر (مش Firestore).
  Future<void> _loadAccessAndProgress() async {
    CourseAccess? access;
    try {
      access = await PlaybackPolicyGuard.courseAccess(widget.courseId);
    } catch (_) {}
    var progress = const <String, dynamic>{};
    try {
      final raw = await DesktopActionsService.instance.call('getMyCourseProgress', {'courseId': widget.courseId});
      // عقد السيرفر: {ok, progress:{courseId, percent, completedLessons, totalLessons, startedAtMs, lastActivityMs}}
      final nested = raw['progress'];
      progress = (nested is Map) ? Map<String, dynamic>.from(nested) : raw;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _access = access;
      _progress = progress;
    });
  }

  /// فيه درس معاينة مجانية؟ لو أيوه، الدروس بتفضل ظاهرة لغير المشتري (المعاينة
  /// المجانية ممنوعة تتقفل)، والحارس بيمنع الباقي.
  bool get _hasFreePreview => _lessons.any((l) => l['isFreePreview'] == true);

  static int _intOf(Map<dynamic, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is num && v > 0) return v.toInt();
      if (v is String) {
        final n = int.tryParse(v);
        if (n != null && n > 0) return n;
      }
    }
    return 0;
  }

  /// دقايق المشاهدة الفعلية: من السيرفر، ولو مش موجودة بنحسبها من الدروس.
  int get _watchedMinutes {
    final fromServer = _intOf(_progress, const ['watchedMinutes', 'minutesWatched']);
    if (fromServer > 0) return fromServer;
    final seconds = _intOf(_progress, const ['watchedSeconds', 'secondsWatched', 'totalWatchedSeconds']);
    if (seconds > 0) return (seconds / 60).round();
    var sum = 0;
    for (var i = 0; i < _lessons.length && i < _completedLessons; i++) {
      final m = _lessons[i]['durationMinutes'];
      if (m is num && m > 0) sum += m.toInt();
    }
    return sum;
  }

  /// نسبة التقدم من السيرفر (percent) لو موجودة.
  int get _percent => _intOf(_progress, const ['percent', 'progressPercent']);

  int get _totalMinutes {
    final fromServer = _intOf(_progress, const ['totalMinutes', 'courseMinutes']);
    if (fromServer > 0) return fromServer;
    var sum = 0;
    for (final l in _lessons) {
      final m = l['durationMinutes'];
      if (m is num && m > 0) sum += m.toInt();
    }
    return sum;
  }

  int get _completedLessons =>
      _intOf(_progress, const ['completedLessons', 'lessonsCompleted', 'completedCount']);

  @override
  Widget build(BuildContext context) {
    final title = (_course?['title'] ?? '').toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(title.isEmpty ? 'الكورس' : title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Row(
        children: [
          const DesktopSideRail(),
          const VerticalDivider(width: 1),
          Expanded(child: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('حاول تاني')),
                ]),
              ),
            );
          }
          final desc = (_course?['description'] ?? '').toString();
          final cover = (_course?['coverUrl'] ?? '').toString().trim();
          final instructor = (_course?['instructorName'] ?? '').toString().trim();
          final price = _course?['price'];
          // DSK-04: الصلاحية من السيرفر — والحقل الغائب معناه «مدى الحياة».
          final access = _access;
          final owned = access?.owned ?? true;
          final expired = access?.expired ?? false;
          final expiresAtMs = access?.expiresAtMs ?? 0;
          final priceText = (price is num && price > 0) ? '${price.toStringAsFixed(0)} ج.م' : '';
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              // هيدر الكورس: غلاف + عنوان + مفهم + سعر + حالة الوصول
              Card(
                key: const ValueKey('desktop-course-header'),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 220,
                          height: 132,
                          child: cover.isEmpty
                              ? Container(
                                  color: AppColors.emeraldLight,
                                  child: const Icon(Icons.school, size: 44, color: AppColors.primaryDark),
                                )
                              : Image.network(cover, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(
                                  color: AppColors.emeraldLight,
                                  child: const Icon(Icons.school, size: 44, color: AppColors.primaryDark),
                                )),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title.isEmpty ? 'الكورس' : title,
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24)),
                            if (instructor.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Row(children: [
                                  const Icon(Icons.person_outline, size: 20, color: AppColors.muted),
                                  const SizedBox(width: 6),
                                  Text(instructor, style: const TextStyle(color: AppColors.muted, fontSize: 16)),
                                ]),
                              ),
                            const SizedBox(height: 10),
                            Wrap(spacing: 10, runSpacing: 8, children: [
                              if (priceText.isNotEmpty)
                                Chip(
                                  label: Text(priceText, style: const TextStyle(fontWeight: FontWeight.w900)),
                                  backgroundColor: AppColors.emeraldLight,
                                ),
                              Chip(
                                key: const ValueKey('desktop-course-access'),
                                label: Text(
                                    expired
                                        ? 'انتهت الصلاحية'
                                        : (expiresAtMs > 0 ? 'صلاحية مؤقتة' : (owned ? 'وصول كامل' : 'مشترك')),
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                backgroundColor: expired
                                    ? Colors.red.shade100
                                    : (owned ? AppColors.emeraldLight : Colors.orange.shade100),
                              ),
                              Chip(
                                label: Text('${_lessons.length} درس', style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (expiresAtMs > 0)
                CourseValidityCountdown(
                  key: const ValueKey('desktop-course-countdown'),
                  courseId: widget.courseId,
                  expiresAtMs: expiresAtMs,
                ),
              if (expired)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    key: const ValueKey('desktop-course-expired'),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Row(children: [
                      Icon(Icons.error_outline, color: Colors.red.shade700, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('انتهت صلاحية الكورس على حسابك. اشترى الكورس تاني عشان تشغّله.',
                            style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF991B1B))),
                      ),
                    ]),
                  ),
                ),
              // DSK-06: التقدم بالدقايق والدروس — نفس أرقام الموبايل.
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Card(
                  key: const ValueKey('desktop-course-progress'),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      const Icon(Icons.insights, color: AppColors.primaryDark, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'شاهدت $_watchedMinutes من $_totalMinutes دقيقة'
                          ' · أكملت $_completedLessons من ${_lessons.length} درس'
                          '${_percent > 0 ? ' · $_percent%' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (desc.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(desc, style: const TextStyle(color: AppColors.muted, height: 1.6)),
                ),
              Text('الدروس (${_lessons.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 8),
              // منع فتح المحتوى المدفوع من غير شراء: القايمة نفسها بتتخفي لغير
              // المشتري، والحارس على السيرفر هو الحاجز الحقيقي.
              if (_access != null && !_access!.owned && !_hasFreePreview)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('محتوى الكورس للمشترين. اشترى الكورس عشان تشوف الدروس.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                )
              else if (_lessons.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('مفيش دروس في الكورس ده لسه.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                ),
              if (_access == null || _access!.owned || _hasFreePreview)
                ..._lessons.map((l) {
                final id = (l['id'] ?? '').toString();
                final name = (l['title'] ?? '').toString();
                final mins = l['durationMinutes'];
                final free = l['isFreePreview'] == true;
                return Card(
                  key: ValueKey('desktop-lesson-$id'),
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: ListTile(
                    leading: const Icon(Icons.play_circle_fill, color: AppColors.primaryDark, size: 32),
                    title: Text(name.isEmpty ? 'درس' : name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text([
                      if (mins is num && mins > 0) '$mins دقيقة',
                      if (free) 'معاينة مجانية',
                    ].join(' · ')),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: id.isEmpty ? null : () => _openLesson(id),
                  ),
                );
              }),
              const SizedBox(height: 22),
              DesktopCourseExtras(
                courseId: widget.courseId,
                price: (price is num) ? price.toDouble() : 0,
                onChanged: _load,
              ),
            ],
          );
        },
          )),
        ],
      ),
    );
  }
}
