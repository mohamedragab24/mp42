import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

/// A-10: عدّاد حجم ومدة محتوى الكورس — **أرقام السيرفر** بعد ما المسودة تتحفظ.
///
/// بيتنادى بـ`getCourseContentStats` (نفس عدّادات `getCoursePricing`)،
/// والحساب المحلي في شاشة الإنشاء معاينة حية بس.
class CourseContentStats extends StatefulWidget {
  const CourseContentStats({super.key, required this.courseId});

  final String courseId;

  @override
  State<CourseContentStats> createState() => _CourseContentStatsState();
}

class _CourseContentStatsState extends State<CourseContentStats> {
  Map<String, dynamic>? _s;
  String _err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('getCourseContentStats')
          .call<Map<String, dynamic>>({'courseId': widget.courseId});
      if (mounted) setState(() => _s = Map<String, dynamic>.from(r.data));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _err = e.message ?? 'تعذر الحساب');
    } catch (e) {
      if (mounted) setState(() => _err = 'تعذر الحساب');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_err.isNotEmpty) {
      return Text(_err, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12.5));
    }
    final s = _s;
    if (s == null) return const Text('جاري حساب حجم ومدة المحتوى...', style: TextStyle(fontSize: 12.5));
    final bytes = (s['bytes'] as num?)?.toDouble() ?? 0;
    final minutes = (s['minutes'] as num?)?.toDouble() ?? 0;
    final gb = bytes / 1073741824;
    final mb = bytes / 1048576;
    final size = bytes <= 0 ? '—' : (gb >= 1 ? '${gb.toStringAsFixed(2)} جيجا' : '${mb.toStringAsFixed(0)} ميجا');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('محتوى الكورس', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('الحجم: $size · المدة: ${minutes.toStringAsFixed(0)} دقيقة', style: const TextStyle(fontSize: 12.5)),
            Text('العدّادات: ${s['videoCount'] ?? 0} فيديو · ${s['fileCount'] ?? 0} ملف · ${s['quizCount'] ?? 0} اختبار',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: _load, child: const Text('تحديث الأرقام')),
            ),
          ],
        ),
      ),
    );
  }
}

/// A-10: نفس الأرقام لكن من `getCoursePricing` (شريحة السعة + أقل سعر) — بتستخدمها
/// شاشة الإنشاء بعد حفظ المسودة عشان السعر يتحقق من السيرفر.
Future<Map<String, dynamic>?> fetchCoursePricing(String courseId) async {
  try {
    final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('getCoursePricing')
        .call<Map<String, dynamic>>({'courseId': courseId});
    return Map<String, dynamic>.from(r.data);
  } catch (_) {
    return null;
  }
}
