// اختبارات المجموعة على ويندوز:
//   getGroupQuizzes {groupId} -> {quizzes:[{id, title, description,
//     questions:[{id, text, type, options[], points}], durationMinutes,
//     attemptsAllowed, hasEssay}]}  (من غير الإجابات الصح)
//   submitGroupQuiz {groupId, quizId, answers:[index للـmcq | نص للسؤال المقالي]}
import 'package:flutter/material.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';

class DesktopGroupQuizzesScreen extends StatefulWidget {
  const DesktopGroupQuizzesScreen({super.key, required this.groupId, this.groupName = ''});

  final String groupId;
  final String groupName;

  @override
  State<DesktopGroupQuizzesScreen> createState() => _DesktopGroupQuizzesScreenState();
}

class _DesktopGroupQuizzesScreenState extends State<DesktopGroupQuizzesScreen> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _quizzes = const [];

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
      final r = await _actions.call('getGroupQuizzes', {'groupId': widget.groupId});
      final raw = r['quizzes'] ?? const [];
      if (!mounted) return;
      setState(() {
        _quizzes = (raw is List ? raw : const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل الاختبارات: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.groupName.isEmpty ? 'اختبارات المجموعة' : 'اختبارات ${widget.groupName}'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const ValueKey('group-quizzes-refresh'),
            tooltip: 'تحديث',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        if (_quizzes.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('مفيش اختبارات في المجموعة دي لسه.', style: TextStyle(color: AppColors.muted)),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _quizzes.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final q = _quizzes[i];
            final id = (q['id'] ?? '').toString();
            final questions = (q['questions'] as List? ?? const []).length;
            final minutes = q['durationMinutes'];
            return Card(
              key: ValueKey('group-quiz-$id'),
              child: ListTile(
                leading: const CircleAvatar(backgroundColor: AppColors.primaryLight, child: Icon(Icons.quiz_outlined, color: AppColors.primaryDark)),
                title: Text((q['title'] ?? 'اختبار').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text([
                  '$questions سؤال',
                  if (minutes is num && minutes > 0) '$minutes دقيقة',
                  if (q['hasEssay'] == true) 'فيه سؤال مقالي',
                ].join(' · ')),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => DesktopGroupQuizTakeScreen(
                    groupId: widget.groupId,
                    quiz: q,
                  ),
                )),
              ),
            );
          },
        );
      }),
    );
  }
}

class DesktopGroupQuizTakeScreen extends StatefulWidget {
  const DesktopGroupQuizTakeScreen({super.key, required this.groupId, required this.quiz});

  final String groupId;
  final Map<String, dynamic> quiz;

  @override
  State<DesktopGroupQuizTakeScreen> createState() => _DesktopGroupQuizTakeScreenState();
}

class _DesktopGroupQuizTakeScreenState extends State<DesktopGroupQuizTakeScreen> {
  final _actions = DesktopActionsService.instance;
  final _essay = <int, TextEditingController>{};
  final _choice = <int, int>{};
  bool _busy = false;
  Map<String, dynamic>? _result;
  String? _error;

  List<Map<String, dynamic>> get _questions => (widget.quiz['questions'] as List? ?? const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .toList();

  @override
  void dispose() {
    for (final c in _essay.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final qs = _questions;
    final answers = <dynamic>[];
    for (var i = 0; i < qs.length; i++) {
      final type = (qs[i]['type'] ?? 'mcq').toString();
      if (type == 'essay') {
        final t = _essay[i]?.text.trim() ?? '';
        if (t.isEmpty) {
          setState(() => _error = 'اكتب إجابة السؤال ${i + 1}.');
          return;
        }
        answers.add(t);
      } else {
        final v = _choice[i];
        if (v == null) {
          setState(() => _error = 'جاوب على السؤال ${i + 1}.');
          return;
        }
        answers.add(v);
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await _actions.call('submitGroupQuiz', {
        'groupId': widget.groupId,
        'quizId': (widget.quiz['id'] ?? '').toString(),
        'answers': answers,
      });
      if (!mounted) return;
      setState(() {
        _result = r;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر إرسال الاختبار: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final qs = _questions;
    return Scaffold(
      appBar: AppBar(title: Text((widget.quiz['title'] ?? 'اختبار').toString()), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if ((widget.quiz['description'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(widget.quiz['description'].toString(), style: const TextStyle(color: AppColors.muted)),
            ),
          if (_result != null) _resultCard(),
          ...List.generate(qs.length, (i) {
            final q = qs[i];
            final type = (q['type'] ?? 'mcq').toString();
            final options = (q['options'] as List? ?? const []).map((e) => e.toString()).toList();
            return Card(
              key: ValueKey('group-quiz-question-$i'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${i + 1}. ${q['text'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, height: 1.5)),
                  const SizedBox(height: 8),
                  if (type == 'essay')
                    TextField(
                      key: ValueKey('group-quiz-essay-$i'),
                      controller: _essay.putIfAbsent(i, TextEditingController.new),
                      minLines: 3,
                      maxLines: 8,
                      enabled: _result == null,
                      decoration: const InputDecoration(hintText: 'اكتب إجابتك...', border: OutlineInputBorder()),
                    )
                  else
                    ...List.generate(options.length, (o) => RadioListTile<int>(
                          key: ValueKey('group-quiz-$i-$o'),
                          value: o,
                          groupValue: _choice[i],
                          dense: true,
                          title: Text(options[o]),
                          onChanged: _result != null ? null : (v) => setState(() => _choice[i] = v ?? 0),
                        )),
                ]),
              ),
            );
          }),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          if (_result == null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('group-quiz-submit'),
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check),
              label: const Text('إرسال الاختبار'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _resultCard() {
    final r = _result!;
    final score = r['score'] ?? r['correct'] ?? r['percent'];
    final total = r['total'] ?? r['totalQuestions'];
    final pending = r['pendingReview'] == true || r['hasEssay'] == true;
    final passed = r['passed'];
    return Card(
      color: AppColors.primaryLight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            passed == true ? 'نجحت في الاختبار' : (pending ? 'اتسلّم — في انتظار مراجعة المفهم' : 'النتيجة'),
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
          ),
          const SizedBox(height: 6),
          if (score != null)
            Text('نتيجتك: $score${total != null ? ' من $total' : ''}', style: const TextStyle(height: 1.5)),
          if (pending)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('فيه سؤال مقالي، فالدرجة النهائية بعد تصحيح المفهم.', style: TextStyle(fontSize: 12.5)),
            ),
        ]),
      ),
    );
  }
}
