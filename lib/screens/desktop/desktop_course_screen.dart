// شاشة الكورس على سطح المكتب: بتقرا من دالة السيرفر desktopCourse (مفيش Firestore
// على ويندوز) وبتعرض الدروس، والضغط على درس بيفتح المشغل.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_api_service.dart';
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الكورس: $e';
        _loading = false;
      });
    }
  }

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
          final expiresAt = _course?['expiresAt'];
          final owned = expiresAt == null;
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
                                label: Text(owned ? 'وصول كامل' : 'مشترك',
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                backgroundColor: owned ? AppColors.emeraldLight : Colors.orange.shade100,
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
              const SizedBox(height: 16),
              if (desc.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(desc, style: const TextStyle(color: AppColors.muted, height: 1.6)),
                ),
              Text('الدروس (${_lessons.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 8),
              if (_lessons.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('مفيش دروس في الكورس ده لسه.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                ),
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
                    onTap: id.isEmpty
                        ? null
                        : () => context.push('/desktop-lesson/${widget.courseId}/$id'),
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
