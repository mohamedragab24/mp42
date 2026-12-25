// أقسام أفعال شاشة الكورس على سطح المكتب: الشراء، الاختبارات، ملفات الكورس،
// التقييم، والشهادة. كلها بتستدعي نفس دوال السيرفر اللي الموبايل بيستدعيها.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/desktop_api_service.dart';
import '../../services/desktop_receipt_service.dart';
import '../../services/payment_receipt_service.dart';
import '../../services/desktop_actions_service.dart';
import '../../theme/app_theme.dart';

class DesktopCourseExtras extends StatefulWidget {
  const DesktopCourseExtras({
    super.key,
    required this.courseId,
    required this.price,
    required this.onChanged,
  });

  final String courseId;
  final double price;

  /// بيتنادى بعد أي إجراء بيغيّر حالة الكورس (شراء / إصدار شهادة).
  final VoidCallback onChanged;

  @override
  State<DesktopCourseExtras> createState() => _DesktopCourseExtrasState();
}

class _DesktopCourseExtrasState extends State<DesktopCourseExtras> {
  final _actions = DesktopActionsService.instance;

  bool _loading = true;
  bool _owned = false;
  bool _busy = false;
  List<Map<String, dynamic>> _quizzes = const [];
  List<Map<String, dynamic>> _files = const [];
  bool _canDownload = false;
  Map<String, dynamic> _rating = const {};
  bool _rated = false;
  bool _eligibleToRate = false;
  bool? _fav;
  bool _favBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final results = await Future.wait<dynamic>([
      _safe(() => _actions.call('isFavorite', {'kind': 'course', 'id': widget.courseId})),
      _safe(() => _actions.purchasedCourseIds()),
      _safe(() => _actions.courseQuizzes(widget.courseId)),
      _safe(() => _actions.courseFiles(widget.courseId)),
      _safe(() => _actions.ratings(courseId: widget.courseId)),
      _safe(() => _actions.myRatingStatus(kind: 'course', courseId: widget.courseId)),
    ]);
    if (!mounted) return;
    final favRes = results[0];
    final ids = results[1];
    final quizzes = results[2];
    final files = results[3];
    final ratings = results[4];
    final status = results[5];
    setState(() {
      _fav = favRes is Map ? favRes['favorite'] == true : null;
      _owned = ids is Set<String> && ids.contains(widget.courseId);
      _quizzes = quizzes is Map
          ? (quizzes['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
          : const [];
      if (files is Map) {
        _files = (files['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _canDownload = files['canDownload'] == true;
      }
      _rating = ratings is Map ? ratings.cast<String, dynamic>() : const {};
      _rated = status is Map && status['rated'] == true;
      _eligibleToRate = status is Map && status['eligible'] == true;
      _loading = false;
    });
  }

  Future<dynamic> _safe(Future<dynamic> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // ------------------------------ الشراء ------------------------------

  Future<void> _toggleFavorite() async {
    final next = !(_fav == true);
    setState(() => _favBusy = true);
    try {
      await _actions.call(next ? 'addFavorite' : 'removeFavorite', {'kind': 'course', 'id': widget.courseId});
      if (!mounted) return;
      setState(() {
        _fav = next;
        _favBusy = false;
      });
      _snack(next ? 'اتضاف للمفضلة.' : 'اتشال من المفضلة.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _favBusy = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر تحديث المفضلة');
    }
  }

  /// W-18: شراء الكورس من ويندوز بيدعم الرصيد أو دفع خارجي + إيصال.
  Future<void> _buy() async {
    final priceText = widget.price > 0 ? '${widget.price.toStringAsFixed(0)} ج.م' : 'الكورس';
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('شراء الكورس'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('سعر الكورس $priceText. اختار طريقة الدفع:'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'balance'),
            child: const Text('رصيد المحفظة'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'external'),
            child: const Text('دفع خارجي (تحويل + إيصال)'),
          ),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('إلغاء'))],
      ),
    );
    if (choice == null) return;
    if (choice == 'balance') {
      await _buyWithMethod('balance', '', null);
      return;
    }
    // دفع خارجي: رقم الحساب + صورة الإيصال.
    final phoneCtrl = TextEditingController();
    PickedReceipt? receipt;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('دفع خارجي'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('حوّل المبلغ على رقم الحساب اللي هيظهر، وبعدها اكتب رقمك وارفع صورة الإيصال.'),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم الحساب/الهاتف اللي دفعت منه'),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(receipt == null ? 'مفيش إيصال مرفوع' : receipt!.name)),
              TextButton(
                onPressed: () async {
                  try {
                    final r = await DesktopReceiptService.instance.pick();
                    if (r != null) setSt(() => receipt = r);
                  } catch (e) {
                    setSt(() {});
                    if (ctx.mounted) {
                      ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                },
                child: const Text('اختار صورة'),
              ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('أرسل الطلب')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (phoneCtrl.text.trim().length < 8) {
      _snack('اكتب رقم الحساب اللي دفعت منه');
      return;
    }
    if (receipt == null) {
      _snack('لازم ترفع صورة إيصال الدفع قبل إرسال الطلب');
      return;
    }
    await _buyWithMethod('external', phoneCtrl.text.trim(), receipt);
  }

  Future<void> _buyWithMethod(String method, String phone, PickedReceipt? receipt) async {
    setState(() => _busy = true);
    try {
      final r = await _actions.purchaseCourse(
        widget.courseId,
        paymentMethod: method,
        phone: phone,
      );
      final already = r['alreadyPurchased'] == true;
      var pid = (r['paymentId'] ?? r['id'] ?? r['orderId'] ?? '').toString();
      final needsReceipt = r.containsKey('needsReceipt') ? r['needsReceipt'] == true : method != 'balance';
      var pending = r['pending'] == true;
      if (!mounted) return;
      if (already) {
        setState(() => _busy = false);
        _snack('الكورس متسجل عندك بالفعل.');
        widget.onChanged();
        await _load();
        return;
      }
      if (needsReceipt && receipt != null) {
        if (pid.isEmpty) {
          setState(() => _busy = false);
          _snack('اتعمل طلب الدفع بس مفيش رقم دفعة لإرفاق الإيصال. جرّب تاني من الموقع.');
          return;
        }
        final up = await DesktopReceiptService.instance.upload(pid, receipt);
        if (!mounted) return;
        setState(() => _busy = false);
        _snack(up.display.isNotEmpty ? up.display : (up.uploaded ? 'الإيصال قيد المراجعة' : 'تعذر رفع الإيصال'));
        widget.onChanged();
        await _load();
        return;
      }
      setState(() => _busy = false);
      if (pending || needsReceipt) {
        _snack('اتعمل طلب دفع ومستني تأكيد. تقدر ترفع الإيصال من الموقع أو الموبايل.');
      } else {
        _snack('تم الشراء. الكورس اتفتح.');
      }
      widget.onChanged();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر إتمام الشراء');
    }
  }

  // ------------------------------ الشهادة ------------------------------

  Future<void> _claimCertificate() async {
    setState(() => _busy = true);
    try {
      final r = await _actions.claimCertificate(widget.courseId);
      final c = (r['certificate'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      final no = (c['certNo'] ?? '').toString();
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(no.isEmpty ? 'تم إصدار الشهادة. هتلاقيها في «شهاداتي».' : 'تم إصدار الشهادة رقم $no.');
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر إصدار الشهادة');
    }
  }

  // ------------------------------ الملفات ------------------------------

  Future<void> _openFile(Map<String, dynamic> f) async {
    final id = (f['id'] ?? '').toString();
    if (id.isEmpty) return;
    // الـPDF بيتفتح في العارض الداخلي بالعلامة المائية (اسم الطالب ورقمه)،
    // مش في المتصفح — عشان الحقوق تتحفظ زي الويب والموبايل.
    final name = (f['name'] ?? f['title'] ?? '').toString();
    final mime = (f['mimeType'] ?? f['contentType'] ?? '').toString();
    final isPdf = mime.contains('pdf') || name.toLowerCase().endsWith('.pdf');
    if (isPdf) {
      await context.push('/desktop-pdf/${widget.courseId}/$id?title=${Uri.encodeComponent(name.isEmpty ? 'ملف الكورس' : name)}');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await _actions.courseFileUrl(courseId: widget.courseId, fileId: id);
      final url = (r['url'] ?? '').toString();
      if (!mounted) return;
      setState(() => _busy = false);
      if (url.isEmpty) {
        _snack('الرابط مش متاح دلوقتي. حاول تاني.');
        return;
      }
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) _snack('تعذّر فتح الملف. تأكد إن فيه برنامج بيقرا النوع ده.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(e is DesktopApiException ? e.message : 'تعذّر فتح الملف');
    }
  }

  // ------------------------------ التقييم ------------------------------

  Future<void> _rate() async {
    var quality = 0;
    var mufhem = 0;
    var hide = false;
    final qualityCtrl = TextEditingController();
    final mufhemCtrl = TextEditingController();
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('قيّم الكورس'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('جودة الكورس', style: TextStyle(fontWeight: FontWeight.w800)),
              _stars(quality, (v) => setLocal(() => quality = v)),
              const SizedBox(height: 10),
              const Text('المُفهم', style: TextStyle(fontWeight: FontWeight.w800)),
              _stars(mufhem, (v) => setLocal(() => mufhem = v)),
              const SizedBox(height: 10),
              TextField(
                controller: qualityCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'تعليق على الكورس (اختياري)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: mufhemCtrl,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'تعليق على المُفهم (اختياري)', border: OutlineInputBorder()),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: hide,
                onChanged: (v) => setLocal(() => hide = v ?? false),
                title: const Text('إخفاء اسمي في التقييم'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: (quality == 0 && mufhem == 0) ? null : () => Navigator.pop(ctx, true),
              child: const Text('إرسال'),
            ),
          ],
        ),
      ),
    );
    if (sent != true) return;
    try {
      await _actions.submitRating(
        kind: 'course',
        courseId: widget.courseId,
        qualityStars: quality,
        mufhemStars: mufhem,
        qualityComment: qualityCtrl.text,
        mufhemComment: mufhemCtrl.text,
        hideName: hide,
      );
      _snack('تم إرسال تقييمك. شكرًا.');
      await _load();
    } catch (e) {
      _snack(e is DesktopApiException ? e.message : 'تعذّر إرسال التقييم');
    }
  }

  Widget _stars(int value, ValueChanged<int> onPick) => Row(
        children: List.generate(5, (i) {
          final n = i + 1;
          return IconButton(
            onPressed: () => onPick(n == value ? 0 : n),
            icon: Icon(n <= value ? Icons.star : Icons.star_border, color: AppColors.gold, size: 28),
            tooltip: '$n',
          );
        }),
      );

  // ------------------------------ العرض ------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final avg = (_rating['average'] is num) ? (_rating['average'] as num).toDouble() : 0.0;
    final count = (_rating['count'] is num) ? (_rating['count'] as num).toInt() : 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton.icon(
          key: const ValueKey('course-favorite-toggle'),
          onPressed: _favBusy ? null : _toggleFavorite,
          icon: _favBusy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_fav == true ? Icons.favorite : Icons.favorite_border,
                  color: _fav == true ? Colors.red : AppColors.muted),
          label: Text(_fav == true ? 'في المفضلة' : 'أضف للمفضلة'),
        ),
      ),
      if (!_owned)
        Card(
          color: AppColors.primaryLight,
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.shopping_cart_outlined, color: AppColors.primaryDark),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.price > 0
                      ? 'الكورس مش متسجل عندك. سعره ${widget.price.toStringAsFixed(0)} ج.م — تقدر تشتريه من المحفظة.'
                      : 'الكورس مش متسجل عندك. اضغط «افتح الكورس» للتسجيل.',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: const ValueKey('desktop-course-buy'),
                onPressed: _busy ? null : _buy,
                child: const Text('شراء الكورس'),
              ),
            ]),
          ),
        ),
      if (_quizzes.isNotEmpty) ...[
        const Text('الاختبارات', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        const SizedBox(height: 8),
        ..._quizzes.map((q) {
          final id = (q['id'] ?? '').toString();
          final st = (q['state'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
          final passed = st['passed'] == true;
          final can = st['canAttempt'] == true;
          final pass = (q['passPercent'] is num) ? (q['passPercent'] as num).toDouble() : 0.0;
          final remaining = (st['remainingAttempts'] is num) ? (st['remainingAttempts'] as num).toInt() : 0;
          return Card(
            key: ValueKey('desktop-quiz-row-$id'),
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ListTile(
              leading: Icon(passed ? Icons.verified : Icons.quiz_outlined, color: passed ? Colors.green : AppColors.primaryDark),
              title: Text((q['title'] ?? 'اختبار').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(passed
                  ? 'نجحت — ${(st['bestPercent'] is num ? (st['bestPercent'] as num).toStringAsFixed(0) : '0')}%'
                  : 'النجاح من ${pass.toStringAsFixed(0)}% • محاولات متبقية: $remaining'),
              trailing: TextButton(
                onPressed: id.isEmpty ? null : () => context.push('/desktop-quiz/${widget.courseId}/$id'),
                child: Text(can || passed ? 'فتح' : 'عرض'),
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
      ],
      if (_files.isNotEmpty) ...[
        const Text('ملفات الكورس', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        const SizedBox(height: 8),
        ..._files.map((f) {
          final size = (f['size'] is num) ? (f['size'] as num).toDouble() : 0.0;
          final sizeLabel = size <= 0
              ? ''
              : (size / (1024 * 1024) >= 1
                  ? '${(size / (1024 * 1024)).toStringAsFixed(1)} ميجا'
                  : '${(size / 1024).toStringAsFixed(0)} كيلو');
          return Card(
            key: ValueKey('desktop-file-${(f['id'] ?? '').toString()}'),
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ListTile(
              leading: const Icon(Icons.description_outlined, color: AppColors.primaryDark),
              title: Text((f['title'] ?? 'ملف').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text([
                if (sizeLabel.isNotEmpty) sizeLabel,
                _canDownload ? 'متاح للتحميل' : 'مشاهدة فقط',
              ].join(' · ')),
              trailing: TextButton(
                onPressed: _busy ? null : () => _openFile(f),
                child: const Text('فتح'),
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
      ],
      const Text('التقييم', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
      const SizedBox(height: 8),
      Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.star, color: AppColors.gold),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                count > 0
                    ? '${avg.toStringAsFixed(1)} من 5 • $count تقييم'
                    : 'مفيش تقييمات للكورس ده لسه.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (_rated)
              const Chip(label: Text('قيّمت الكورس'))
            else if (_eligibleToRate)
              FilledButton(
                key: const ValueKey('desktop-course-rate'),
                onPressed: _rate,
                child: const Text('قيّم'),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        key: const ValueKey('desktop-course-certificate'),
        onPressed: _busy ? null : _claimCertificate,
        icon: const Icon(Icons.workspace_premium_outlined),
        label: const Text('إصدار الشهادة'),
      ),
      const SizedBox(height: 8),
      const Text(
        'الشهادة بتتصدر بعد إتمام دروس الكورس والنجاح في الاختبار النهائي (لو موجود).',
        style: TextStyle(color: AppColors.muted, fontSize: 13),
      ),
    ]);
  }
}
