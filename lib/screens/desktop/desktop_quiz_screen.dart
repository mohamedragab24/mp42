// اختبار كورس على سطح المكتب — نفس منطق شاشة الموبايل:
// الأسئلة الاختيارية بتتصحح فورًا، المقالية بتستنى مراجعة المفهم،
// وآخر محاولة فاشلة بتقفل الاختبار لحد ما المحاولات تتجدد.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_api_service.dart';
import '../../services/desktop_actions_service.dart';
import '../../theme/app_theme.dart';

class DesktopQuizScreen extends StatefulWidget {
  const DesktopQuizScreen({super.key, required this.courseId, required this.quizId});

  final String courseId;
  final String quizId;

  @override
  State<DesktopQuizScreen> createState() => _DesktopQuizScreenState();
}

class _DesktopQuizScreenState extends State<DesktopQuizScreen> {
  final _actions = DesktopActionsService.instance;
  final List<TextEditingController> _essay = [];
  List<Map<String, dynamic>> _questions = const [];
  List<dynamic> _answers = const [];
  Map<String, dynamic> _quiz = const {};
  Map<String, dynamic> _state = const {};
  Map<String, dynamic>? _result;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _essay) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final data = await _actions.courseQuizzes(widget.courseId);
      final items = (data['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      Map<String, dynamic>? found;
      for (final it in items) {
        if ((it['id'] ?? '').toString() == widget.quizId) found = it;
      }
      if (found == null) {
        if (!mounted) return;
        setState(() {
          _error = 'الاختبار ده مش موجود في الكورس (يمكن اتشال أو اتقفل).';
          _loading = false;
        });
        return;
      }
      final questions = (found['questions'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      for (final c in _essay) {
        c.dispose();
      }
      _essay
        ..clear()
        ..addAll(List.generate(questions.length, (_) => TextEditingController()));
      if (!mounted) return;
      setState(() {
        _quiz = found!;
        _state = (found['state'] as Map?)?.cast<String, dynamic>() ?? const {};
        _questions = questions;
        _answers = List<dynamic>.filled(questions.length, null);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الاختبار: $e';
        _loading = false;
      });
    }
  }

  bool get _canAttempt => _state['canAttempt'] == true;

  String _date(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  double _num(Map<String, dynamic> m, String k) => (m[k] is num) ? (m[k] as num).toDouble() : 0;
  int _int(Map<String, dynamic> m, String k) => (m[k] is num) ? (m[k] as num).toInt() : 0;

  Future<void> _submit() async {
    final out = <dynamic>[];
    for (var i = 0; i < _questions.length; i++) {
      final type = (_questions[i]['type'] ?? 'mcq').toString();
      if (type == 'essay') {
        final text = _essay[i].text.trim();
        if (text.isEmpty) {
          _snack('أجب عن السؤال ${i + 1}');
          return;
        }
        out.add(text);
      } else {
        if (_answers[i] == null) {
          _snack('أجب عن السؤال ${i + 1}');
          return;
        }
        out.add(_answers[i]);
      }
    }
    setState(() => _busy = true);
    try {
      final r = await _actions.submitCourseQuiz(courseId: widget.courseId, quizId: widget.quizId, answers: out);
      if (!mounted) return;
      setState(() {
        _result = r;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر إرسال الاختبار');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final title = (_quiz['title'] ?? 'اختبار').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(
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
          if (_result != null) return _resultView(_result!);
          return DesktopPage(
            maxWidth: 900,
            child: ListView(
              children: [
                if (!_canAttempt) _lockedBanner(),
                Text(
                  'النجاح من ${_num(_quiz, 'passPercent').toStringAsFixed(0)}% • المحاولات المتبقية: ${_int(_state, 'remainingAttempts')} من ${_int(_quiz, 'attemptsAllowed')}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < _questions.length; i++) _questionCard(i, _questions[i]),
                const SizedBox(height: 12),
                Row(children: [
                  FilledButton.icon(
                    key: const ValueKey('desktop-quiz-submit'),
                    onPressed: (_busy || !_canAttempt) ? null : _submit,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                    label: const Text('إرسال الاختبار'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(onPressed: () => context.pop(), child: const Text('رجوع')),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _lockedBanner() {
    final passed = _state['passed'] == true;
    final lockedUntil = _int(_state, 'lockedUntilMs');
    final msg = passed
        ? 'نجحت في هذا الاختبار بنسبة ${_num(_state, 'bestPercent').toStringAsFixed(0)}%'
        : lockedUntil > DateTime.now().millisecondsSinceEpoch
            ? 'الاختبار مقفل حتى ${_date(lockedUntil)} بعد استنفاد المحاولات'
            : 'انتهت محاولات هذا الاختبار';
    return Card(
      color: AppColors.primaryLight,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Icon(passed ? Icons.check_circle : Icons.lock_outline, color: AppColors.primaryDark),
          const SizedBox(width: 10),
          Expanded(child: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      ),
    );
  }

  Widget _questionCard(int i, Map<String, dynamic> q) {
    final type = (q['type'] ?? 'mcq').toString();
    final options = (q['options'] as List? ?? const []).map((e) => e.toString()).toList();
    final imageUrl = (q['imageUrl'] ?? '').toString();
    final points = _num(q, 'points');
    return Card(
      key: ValueKey('desktop-quiz-q$i'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${i + 1}. ${(q['text'] ?? '').toString()}  (${points.toStringAsFixed(points % 1 == 0 ? 0 : 1)} درجة)',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          if (imageUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(imageUrl, height: 220, fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
          const SizedBox(height: 8),
          if (type == 'essay')
            TextField(
              key: ValueKey('desktop-quiz-essay$i'),
              controller: _essay[i],
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: 'اكتب إجابتك',
                border: OutlineInputBorder(),
              ),
            )
          else
            ...List.generate(options.length, (o) {
              return RadioListTile<int>(
                value: o,
                // ignore: deprecated_member_use
                groupValue: _answers[i] is int ? _answers[i] as int : null,
                onChanged: _canAttempt
                    ? (v) => setState(() => _answers[i] = v)
                    : null,
                title: Text(options[o]),
                contentPadding: EdgeInsets.zero,
              );
            }),
        ]),
      ),
    );
  }

  Widget _resultView(Map<String, dynamic> r) {
    final passed = r['passed'] == true;
    final pending = r['pendingReview'] == true;
    final percent = _num(r, 'percent');
    final attempt = _int(r, 'attemptNumber');
    final remaining = _int(r, 'remainingAttempts');
    final exhausted = r['exhausted'] == true;
    final lockedUntil = _int(r, 'lockedUntilMs');
    return Center(
      child: DesktopPage(
        maxWidth: 720,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(passed ? Icons.check_circle : Icons.cancel,
              size: 84, color: passed ? Colors.green : Colors.redAccent),
          const SizedBox(height: 12),
          Text(passed ? 'نجحت في الاختبار' : 'لم تصل لدرجة النجاح',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Text('النتيجة: ${percent.toStringAsFixed(0)}% • المحاولة $attempt',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          if (pending)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('الأسئلة المقالية بانتظار مراجعة المُفهم، والنتيجة النهائية تُحتسب بعدها.',
                  textAlign: TextAlign.center),
            ),
          if (!passed && remaining > 0)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('المحاولات المتبقية: $remaining')),
          if (exhausted && lockedUntil > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('انتهت المحاولات ويُفتح الاختبار مجددًا بعد ${_date(lockedUntil)}',
                  textAlign: TextAlign.center),
            ),
          const SizedBox(height: 18),
          Wrap(spacing: 12, children: [
            FilledButton(onPressed: () => context.pop(passed), child: const Text('رجوع')),
            if (!passed && remaining > 0 && !exhausted)
              OutlinedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          ]),
        ]),
      ),
    );
  }
}
