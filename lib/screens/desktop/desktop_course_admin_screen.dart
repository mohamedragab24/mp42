import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/r2_upload.dart';
import '../../theme/app_theme.dart';

/// W-45: ملفات الكورس واختباراته للمُفهّم من ويندوز.
/// (الدروس والرفع و«إرسال للمراجعة» موجودين في «كورساتي»؛ هنا الملفات والاختبارات.)
class DesktopCourseAdminScreen extends StatefulWidget {
  const DesktopCourseAdminScreen({super.key, required this.courseId});

  final String courseId;

  @override
  State<DesktopCourseAdminScreen> createState() => _DesktopCourseAdminScreenState();
}

class _DesktopCourseAdminScreenState extends State<DesktopCourseAdminScreen> with SingleTickerProviderStateMixin {
  final _actions = DesktopActionsService.instance;
  final _api = DesktopApiService();
  late final TabController _tabs = TabController(length: 2, vsync: this);

  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _files = const [];
  List<Map<String, dynamic>> _attempts = const [];
  String _courseTitle = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _api.courseDetail(widget.courseId);
      final c = (detail['course'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      List<Map<String, dynamic>> files = const [];
      List<Map<String, dynamic>> attempts = const [];
      try {
        final f = await _actions.call('listCourseFiles', {'courseId': widget.courseId});
        files = (f['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      } catch (_) {}
      try {
        final a = await _actions.call('listCourseQuizAttempts', {'courseId': widget.courseId});
        final raw = a['items'] ?? a['attempts'];
        if (raw is List) {
          attempts = raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _courseTitle = (c['title'] ?? '').toString();
        _files = files;
        _attempts = attempts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _msg(e);
        _loading = false;
      });
    }
  }

  Future<void> _uploadFile() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    final path = picked?.files.single.path;
    if (path == null) return;
    final file = File(path);
    final name = file.uri.pathSegments.last;
    final titleCtrl = TextEditingController(text: name.replaceAll('.pdf', ''));
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('عنوان الملف'),
        content: TextField(controller: titleCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'العنوان')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, titleCtrl.text.trim()), child: const Text('ارفع')),
        ],
      ),
    );
    titleCtrl.dispose();
    if (title == null || title.isEmpty) return;
    setState(() => _busy = true);
    try {
      final size = await file.length();
      final up = await _actions.call('createCourseFileUploadUrl', {
        'courseId': widget.courseId,
        'fileName': name,
        'contentType': 'application/pdf',
        'size': size,
      });
      final url = (up['url'] ?? '').toString();
      final key = (up['key'] ?? '').toString();
      if (url.isEmpty || key.isEmpty) throw Exception('رابط الرفع غير مكتمل من السيرفر');
      await R2Uploader.put(url: url, file: file, contentType: 'application/pdf');
      await _actions.call('registerCourseFile', {
        'courseId': widget.courseId,
        'key': key,
        'title': title,
        'size': size,
        'contentType': 'application/pdf',
      });
      _snack('اترفع الملف.');
      await _load();
    } catch (e) {
      _snack('تعذّر الرفع: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createQuiz() async {
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _CourseQuizDialog());
    if (result == null) return;
    setState(() => _busy = true);
    try {
      await _actions.call('createCourseQuiz', {
        'courseId': widget.courseId,
        'title': result['title'],
        'placement': 'final',
        'passPercent': 50,
        'attemptsAllowed': 3,
        'lockDays': 7,
        'questions': result['questions'],
      });
      _snack('اتعمل الاختبار.');
      await _load();
    } catch (e) {
      _snack('تعذّر إنشاء الاختبار: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grade(Map<String, dynamic> attempt) async {
    final uid = (attempt['uid'] ?? '').toString();
    final quizId = (attempt['quizId'] ?? '').toString();
    final attemptNumber = int.tryParse('${attempt['attemptNumber'] ?? 1}') ?? 1;
    if (uid.isEmpty || quizId.isEmpty) {
      _snack('بيانات المحاولة ناقصة.');
      return;
    }
    final ctrl = TextEditingController();
    final score = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تصحيح المقالي'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'الدرجة النهائية (من ١٠٠)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    ctrl.dispose();
    final value = int.tryParse(score ?? '');
    if (value == null) return;
    setState(() => _busy = true);
    try {
      // essayScores مفتاحها ترتيب السؤال (index) وقيمتها الدرجة — هنا درجة واحدة إجمالية.
      await _actions.call('gradeCourseQuizAttempt', {
        'courseId': widget.courseId,
        'quizId': quizId,
        'uid': uid,
        'attemptNumber': attemptNumber,
        'essayScores': {'0': value},
      });
      _snack('اتحفظت الدرجة.');
      await _load();
    } catch (e) {
      _snack('تعذّر التصحيح: ${_msg(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(_courseTitle.isEmpty ? 'ملفات واختبارات الكورس' : _courseTitle),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
        bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'الملفات'), Tab(text: 'الاختبارات')]),
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ]),
          );
        }
        return TabBarView(controller: _tabs, children: [_filesTab(), _quizzesTab()]);
      }),
    );
  }

  Widget _filesTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        Row(children: [
          FilledButton.icon(
            key: const ValueKey('desktop-course-upload-file'),
            onPressed: _busy ? null : _uploadFile,
            icon: const Icon(Icons.upload_file),
            label: const Text('ارفع PDF'),
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(right: 16), child: SizedBox(width: 90, child: LinearProgressIndicator())),
        ]),
        const SizedBox(height: 12),
        if (_files.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('مفيش ملفات على الكورس لسه.', style: TextStyle(color: AppColors.muted)))
        else
          ..._files.map((f) => Card(
                child: ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.primaryDark),
                  title: Text((f['title'] ?? 'ملف').toString()),
                  subtitle: Text('${(((f['size'] ?? 0) is num) ? (f['size'] as num) / 1048576 : 0).toStringAsFixed(1)} م.ب'),
                ),
              )),
      ]),
    );
  }

  Widget _quizzesTab() {
    return DesktopPage(
      child: ListView(padding: const EdgeInsets.all(18), children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-course-create-quiz'),
            onPressed: _busy ? null : _createQuiz,
            icon: const Icon(Icons.quiz_outlined),
            label: const Text('أنشئ اختبار'),
          ),
        ),
        const SizedBox(height: 14),
        const Text('محاولات الطلاب', style: TextStyle(fontWeight: FontWeight.w800)),
        if (_attempts.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('مفيش محاولات لسه.', style: TextStyle(color: AppColors.muted)))
        else
          ..._attempts.map((a) {
            final name = (a['learnerName'] ?? a['fullName'] ?? a['uid'] ?? '').toString();
            final score = (a['score'] ?? a['percent'] ?? '').toString();
            final needsGrading = a['needsGrading'] == true || (a['status'] ?? '').toString() == 'pending';
            return Card(
              child: ListTile(
                leading: const Icon(Icons.assignment_turned_in_outlined),
                title: Text(name.isEmpty ? 'محاولة' : name),
                subtitle: Text([
                  if ((a['quizTitle'] ?? '').toString().isNotEmpty) (a['quizTitle']).toString(),
                  if (score.isNotEmpty) 'الدرجة: $score',
                  if (needsGrading) 'مستنية تصحيح',
                ].join(' · ')),
                trailing: needsGrading
                    ? TextButton(
                        key: ValueKey('desktop-grade-${a['uid']}-${a['attemptNumber']}'),
                        onPressed: _busy ? null : () => _grade(a),
                        child: const Text('صحّح'),
                      )
                    : null,
              ),
            );
          }),
      ]),
    );
  }
}

/// حوار إنشاء اختبار: عنوان + أسئلة (اختيار من متعدد أو مقالي) بدرجات.
class _CourseQuizDialog extends StatefulWidget {
  const _CourseQuizDialog();

  @override
  State<_CourseQuizDialog> createState() => _CourseQuizDialogState();
}

class _QQ {
  final text = TextEditingController();
  final options = List.generate(4, (_) => TextEditingController());
  final points = TextEditingController(text: '1');
  int correct = 0;
  bool essay = false;
}

class _CourseQuizDialogState extends State<_CourseQuizDialog> {
  final _title = TextEditingController(text: 'الاختبار النهائي');
  final List<_QQ> _qs = [_QQ()];

  @override
  void dispose() {
    _title.dispose();
    for (final q in _qs) {
      q.text.dispose();
      for (final o in q.options) {
        o.dispose();
      }
      q.points.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>>? _questions() {
    final out = <Map<String, dynamic>>[];
    for (final q in _qs) {
      final text = q.text.text.trim();
      if (text.isEmpty) return null;
      final points = int.tryParse(q.points.text.trim()) ?? 1;
      if (q.essay) {
        out.add({'type': 'essay', 'text': text, 'points': points});
        continue;
      }
      final opts = [for (final o in q.options) o.text.trim()];
      final nonEmpty = [for (var k = 0; k < opts.length; k++) if (opts[k].isNotEmpty) k];
      if (nonEmpty.length < 2 || !nonEmpty.contains(q.correct)) return null;
      out.add({
        'type': 'mcq',
        'text': text,
        'options': [for (final k in nonEmpty) opts[k]],
        'correct': nonEmpty.indexOf(q.correct),
        'points': points,
      });
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اختبار جديد'),
      content: SizedBox(
        width: 580,
        child: ListView(shrinkWrap: true, children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان الاختبار')),
          const SizedBox(height: 10),
          for (var i = 0; i < _qs.length; i++) ...[
            Row(children: [
              Expanded(
                child: TextField(controller: _qs[i].text, decoration: InputDecoration(labelText: 'السؤال ${i + 1}')),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _qs[i].points,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الدرجة'),
                ),
              ),
            ]),
            Row(children: [
              const Text('مقالي'),
              Switch(value: _qs[i].essay, onChanged: (v) => setState(() => _qs[i].essay = v)),
            ]),
            if (!_qs[i].essay)
              ...List.generate(4, (k) => Row(children: [
                    Radio<int>(
                      value: k,
                      groupValue: _qs[i].correct,
                      onChanged: (v) => setState(() => _qs[i].correct = v ?? 0),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _qs[i].options[k],
                        decoration: InputDecoration(labelText: 'اختيار ${k + 1}'),
                      ),
                    ),
                  ])),
            const Divider(height: 26),
          ],
          TextButton.icon(
            onPressed: () => setState(() => _qs.add(_QQ())),
            icon: const Icon(Icons.add),
            label: const Text('أضف سؤال'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final qs = _questions();
            if (qs == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('كل سؤال لازم يكون ليه نص، والاختيار من متعدد محتاج اختيارين وإجابة صح.')),
              );
              return;
            }
            Navigator.pop(context, {'title': _title.text.trim(), 'questions': qs});
          },
          child: const Text('إنشاء'),
        ),
      ],
    );
  }
}
