// رفع كورس جديد من ويندوز. ويندوز مالوش Firestore ولا Storage plugin، فالمسار:
//   createCourseUploadUrl {kind:"cover"|"video", contentType, size, fileName?}
//     -> {url, key, method:"PUT", headers}  وبعدها PUT للملف على الرابط.
//   createCourse {title, description, price, capacityTier, coverKey?, lessons:[{title, description?, videoKey?, durationMinutes?}]}
//     -> {ok, courseId, reviewStatus:"draft"}
//   submitForReview {kind:"course", id} لما المستخدم يختار يبعته للمراجعة فورًا.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../services/desktop_actions_service.dart';
import '../../services/categories_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/pricing_service.dart';
import '../../theme/app_theme.dart';
import 'desktop_category_select.dart';

class _LessonDraft {
  _LessonDraft();
  final title = TextEditingController();
  final description = TextEditingController();
  final duration = TextEditingController();
  String videoKey = '';
  String videoName = '';
}

class DesktopCourseCreateScreen extends StatefulWidget {
  const DesktopCourseCreateScreen({super.key});

  @override
  State<DesktopCourseCreateScreen> createState() => _DesktopCourseCreateScreenState();
}

class _DesktopCourseCreateScreenState extends State<DesktopCourseCreateScreen> {
  final _actions = DesktopActionsService.instance;
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _price = TextEditingController();
  final List<_LessonDraft> _lessons = [_LessonDraft()];

  String _tier = '';
  // تصنيف الكورس من `getCategories` (السيرفر) — مفيش تصنيفات مكتوبة هنا.
  DesktopCategoryValue _category = const DesktopCategoryValue();

  /// D-09: الشرائح والأرضيات من السيرفر بس (`getCoursePricing`) — مفيش جدول
  /// مكتوب في الكود. لو النداء فشل مفيش اختيار شريحة ولا إرسال للمراجعة.
  CoursePricing? _pricing;
  String _coverKey = '';
  String _coverName = '';
  bool _busy = false;
  String _progress = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPricing();
  }

  Future<void> _loadPricing() async {
    try {
      // عقد السيرفر: getCoursePricing {totalBytes, totalMinutes} → {minPriceEGP, tiers}.
      var totalMinutes = 0;
      for (final l in _lessons) {
        final m = int.tryParse(l.duration.text.trim());
        if (m != null && m > 0) totalMinutes += m;
      }
      final d = await _actions.call('getCoursePricing', {
        'totalBytes': 0,
        'totalMinutes': totalMinutes,
      });
      final p = CoursePricing.fromMap(d);
      if (!mounted) return;
      if (p.tiers.isEmpty) {
        setState(() => _error = 'تعذّر تحميل شرائح الأسعار. حدّث الصفحة وجرّب تاني.');
        return;
      }
      setState(() {
        _pricing = p;
        _error = null;
        if (!_tierIds.contains(_tier)) _tier = _tierIds.first;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تحميل شرائح الأسعار. حدّث الصفحة وجرّب تاني.');
    }
  }

  List<String> get _tierIds {
    final p = _pricing;
    if (p == null || p.tiers.isEmpty) return const <String>[];
    return p.tiers.map((t) => t.id).toList();
  }

  int _floorFor(String id) => _pricing?.tierById(id)?.floor ?? 0;

  String _labelFor(String id) {
    final t = _pricing?.tierById(id);
    if (t != null && t.label.isNotEmpty) return t.label;
    return id;
  }

  /// D-09: عدّاد الدقايق من الدروس المكتوبة (الحجم الفعلي بيتحسب على السيرفر
  /// من ملفات R2 وقت الإرسال).
  int get _totalMinutes {
    var total = 0;
    for (final l in _lessons) {
      final m = int.tryParse(l.duration.text.trim());
      if (m != null && m > 0) total += m;
    }
    return total;
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _price.dispose();
    for (final l in _lessons) {
      l.title.dispose();
      l.description.dispose();
      l.duration.dispose();
    }
    super.dispose();
  }

  String _mimeOf(String path, String fallback) {
    final p = path.toLowerCase();
    if (p.endsWith('.jpg') || p.endsWith('.jpeg')) return 'image/jpeg';
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    if (p.endsWith('.mp4')) return 'video/mp4';
    if (p.endsWith('.webm')) return 'video/webm';
    if (p.endsWith('.mov')) return 'video/quicktime';
    if (p.endsWith('.pdf')) return 'application/pdf';
    return fallback;
  }

  /// بيرفع ملف بالمسار اللي رجع من createCourseUploadUrl ويرجّع الـkey.
  Future<String> _upload({
    required String kind,
    required File file,
    required String contentType,
    String courseId = '',
  }) async {
    final size = await file.length();
    final r = await _actions.call('createCourseUploadUrl', {
      'kind': kind,
      if (courseId.isNotEmpty) 'courseId': courseId,
      'contentType': contentType,
      'size': size,
      'fileName': file.uri.pathSegments.last,
    });
    final url = (r['url'] ?? '').toString();
    final key = (r['key'] ?? '').toString();
    if (url.isEmpty || key.isEmpty) {
      throw Exception('السيرفر مرجّعش رابط رفع صالح.');
    }
    final headers = <String, String>{};
    final rawHeaders = r['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) => headers[k.toString()] = v.toString());
    }
    headers.putIfAbsent('Content-Type', () => contentType);
    final req = http.Request((r['method'] ?? 'PUT').toString().toUpperCase(), Uri.parse(url));
    req.headers.addAll(headers);
    req.bodyBytes = await file.readAsBytes();
    final res = await http.Response.fromStream(await req.send());
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('فشل رفع الملف (${res.statusCode}).');
    }
    return key;
  }

  Future<void> _pickCover() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp']);
    final path = picked?.files.single.path;
    if (path == null) return;
    final file = File(path);
    final size = await file.length();
    if (size > 10 * 1024 * 1024) {
      setState(() => _error = 'صورة الغلاف لازم تكون ١٠ ميجا أو أقل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _progress = 'بيرفع صورة الغلاف...';
    });
    try {
      final key = await _upload(kind: 'cover', file: file, contentType: _mimeOf(path, 'image/jpeg'));
      if (!mounted) return;
      setState(() {
        _coverKey = key;
        _coverName = picked!.files.single.name;
        _busy = false;
        _progress = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = '';
        _error = e is DesktopApiException ? e.message : 'تعذّر رفع الغلاف: $e';
      });
    }
  }

  Future<void> _pickVideo(int index) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['mp4', 'webm', 'mov']);
    final path = picked?.files.single.path;
    if (path == null) return;
    final file = File(path);
    final size = await file.length();
    if (size > 2 * 1024 * 1024 * 1024) {
      setState(() => _error = 'الفيديو لازم يكون ٢ جيجا أو أقل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _progress = 'بيرفع فيديو الدرس ${index + 1}...';
    });
    try {
      final key = await _upload(kind: 'video', file: file, contentType: _mimeOf(path, 'video/mp4'));
      if (!mounted) return;
      setState(() {
        _lessons[index].videoKey = key;
        _lessons[index].videoName = picked!.files.single.name;
        _busy = false;
        _progress = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = '';
        _error = e is DesktopApiException ? e.message : 'تعذّر رفع الفيديو: $e';
      });
    }
  }

  Future<void> _submit({required bool forReview}) async {
    final title = _title.text.trim();
    final desc = _desc.text.trim();
    final price = double.tryParse(_price.text.trim());
    if (title.length < 3) {
      setState(() => _error = 'عنوان الكورس لازم ٣ حروف على الأقل.');
      return;
    }
    if (desc.isEmpty) {
      setState(() => _error = 'وصف الكورس مطلوب.');
      return;
    }
    if (_category.isEmpty || _category.path.isEmpty) {
      setState(() => _error = 'اختر تصنيف الكورس.');
      return;
    }
    final catOption = CategoriesService.instance.cached.option(_category.groupId, _category.optionId);
    if (catOption?.freeText == true && _category.otherText.trim().isEmpty) {
      setState(() => _error = 'اكتب التصنيف في الخانة المخصصة.');
      return;
    }
    final floor = _floorFor(_tier);
    if (price == null || price < floor) {
      setState(() => _error = 'سعر الشريحة «${_labelFor(_tier)}» لازم يكون $floor ج.م أو أكثر.');
      return;
    }
    final lessons = <Map<String, dynamic>>[];
    for (final l in _lessons) {
      final t = l.title.text.trim();
      if (t.isEmpty) continue;
      final d = int.tryParse(l.duration.text.trim());
      lessons.add({
        'title': t,
        if (l.description.text.trim().isNotEmpty) 'description': l.description.text.trim(),
        if (l.videoKey.isNotEmpty) 'videoKey': l.videoKey,
        if (d != null && d > 0) 'durationMinutes': d,
      });
    }
    setState(() {
      _busy = true;
      _error = null;
      _progress = 'بيتعمل الكورس...';
    });
    try {
      final r = await _actions.call('createCourse', {
        'title': title,
        'description': desc,
        'price': price,
        'capacityTier': _tier,
        ..._category.toFields(),
        if (_coverKey.isNotEmpty) 'coverKey': _coverKey,
        'lessons': lessons,
      });
      final id = (r['courseId'] ?? r['id'] ?? '').toString();
      if (id.isEmpty) throw Exception('السيرفر مرجّعش رقم الكورس.');
      if (forReview) {
        setState(() => _progress = 'بيتبعت للمراجعة...');
        await _actions.call('submitForReview', {'kind': 'course', 'id': id});
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(forReview
            ? 'اتعمل الكورس واترسل للمراجعة. هيظهر للطلاب بعد الموافقة.'
            : 'اتعمل الكورس كمسودة. تقدر تبعته للمراجعة من «كورساتي كمُفهم».'),
      ));
      context.go('/desktop-teaching-courses');
    } catch (e) {
      if (!mounted) return;
      final msg = e is DesktopApiException ? e.message : 'تعذّر إنشاء الكورس: $e';
      setState(() {
        _busy = false;
        _progress = '';
        _error = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final floor = _floorFor(_tier);
    return Scaffold(
      appBar: AppBar(title: const Text('رفع كورس جديد'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('بيانات الكورس', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('course-title'),
            controller: _title,
            decoration: const InputDecoration(labelText: 'عنوان الكورس', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('course-desc'),
            controller: _desc,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'وصف الكورس', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          DesktopCategorySelect(
            keyPrefix: 'desktop-course-category',
            value: _category,
            onChanged: (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const ValueKey('course-tier'),
            value: _tier,
            decoration: const InputDecoration(labelText: 'سعة الكورس', border: OutlineInputBorder()),
            items: _tierIds
                .map((id) => DropdownMenuItem(
                      value: id,
                      child: Text('${_labelFor(id)} — أقل سعر ${_floorFor(id)} ج.م'),
                    ))
                .toList(),
            onChanged: _busy
                ? null
                : (v) {
                    if (v == null) return;
                    setState(() {
                      _tier = v;
                      final current = double.tryParse(_price.text.trim());
                      if (current == null || current < _floorFor(v)) _price.text = '${_floorFor(v)}';
                    });
                  },
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('course-price'),
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'السعر (ج.م)',
              helperText: 'أقل سعر للشريحة دي $floor ج.م',
              border: const OutlineInputBorder(),
            ),
          ),
          if ((_pricing?.commissionLine ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_pricing!.commissionLine,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.6)),
            ),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(
              key: const ValueKey('course-cover'),
              onPressed: _busy ? null : _pickCover,
              icon: const Icon(Icons.image_outlined),
              label: Text(_coverName.isEmpty ? 'اختر صورة الغلاف' : 'الغلاف: $_coverName'),
            ),
            const SizedBox(width: 10),
            if (_coverKey.isNotEmpty)
              const Row(children: [Icon(Icons.check_circle, color: AppColors.primaryDark, size: 18), SizedBox(width: 4), Text('اترفع')]),
          ]),
          const SizedBox(height: 20),
          Row(children: [
            const Expanded(child: Text('الدروس', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
            TextButton.icon(
              onPressed: _busy ? null : () => setState(() => _lessons.add(_LessonDraft())),
              icon: const Icon(Icons.add),
              label: const Text('درس'),
            ),
          ]),
          ...List.generate(_lessons.length, (i) {
            final l = _lessons[i];
            return Card(
              key: ValueKey('lesson-$i'),
              elevation: 0,
              color: AppColors.paperDim,
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: l.title,
                        decoration: InputDecoration(labelText: 'عنوان الدرس ${i + 1}', border: const OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: l.duration,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'الدقايق', border: OutlineInputBorder()),
                      ),
                    ),
                    IconButton(
                      tooltip: 'حذف الدرس',
                      onPressed: _busy || _lessons.length == 1 ? null : () => setState(() => _lessons.removeAt(i)),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  TextField(
                    controller: l.description,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'وصف الدرس (اختياري)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickVideo(i),
                      icon: const Icon(Icons.video_file_outlined),
                      label: Text(l.videoName.isEmpty ? 'اختر فيديو الدرس' : l.videoName),
                    ),
                    const SizedBox(width: 10),
                    if (l.videoKey.isNotEmpty)
                      const Row(children: [Icon(Icons.check_circle, color: AppColors.primaryDark, size: 18), SizedBox(width: 4), Text('اترفع')]),
                  ]),
                ]),
              ),
            );
          }),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          if (_progress.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              Text(_progress),
            ]),
          ],
          const SizedBox(height: 12),
          Text('إجمالي مدة الدروس: $_totalMinutes دقيقة', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 18),
          Row(children: [
            FilledButton.icon(
              key: const ValueKey('course-save-draft'),
              onPressed: _busy ? null : () => _submit(forReview: false),
              icon: const Icon(Icons.save_outlined),
              label: const Text('حفظ كمسودة'),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const ValueKey('course-submit-review'),
              onPressed: (_busy || _tierIds.isEmpty) ? null : () => _submit(forReview: true),
              icon: const Icon(Icons.send_outlined),
              label: const Text('إرسال للمراجعة'),
            ),
          ]),
        ],
      ),
    );
  }
}
