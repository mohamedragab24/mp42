import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/api_functions.dart';
import '../services/admin_view_mode.dart';
import '../services/pricing_service.dart';
import '../services/r2_upload.dart';
import '../theme/app_theme.dart';
import '../widgets/course_content_stats.dart';
import '../widgets/desktop_playback_key.dart';
import '../widgets/category_select.dart';
import '../widgets/quiz_editor.dart';
import '../widgets/identity_gate.dart';

class _LessonDraft {
  final title = TextEditingController();
  File? video;
  String videoName = '';
  bool freePreview = false;
  /// ملف PDF اختياري مع الدرس
  File? pdf;
  String pdfName = '';
  /// اختبار نصي اختياري بعد هذا الدرس
  QuizDraft? quiz;
}

/// إضافة كورس جديد من التطبيق: بيانات الكورس + غلاف + دروس (فيديو لكل درس) تُرفع إلى R2.
/// يُحفظ الكورس بحالة `pending` وينتظر اعتماد الإدارة قبل ظهوره للعامة.
/// نص إقرار الملكية الفكرية (بنص المستخدم حرفيًا) ونسخته.
/// النسخة بتتسجل مع كل كورس عشان لو الصياغة اتغيرت نعرف كل واحد وافق على أنهي نسخة.
const String kIpDeclarationVersion = '2026-12-18';
const String kIpDeclarationText =
    'أقر بأن هذا الكورس من تأليفي وإنشائي، وأنني صاحبه الوحيد، وأن محتواه وملفاته ليست مملوكة لأي شخص أو جهة أخرى، ولم أنشره أو أبيعه باسم غيري. وأتحمل المسؤولية الكاملة عن المحتوى وعن أي مطالبة بحقوق ملكية فكرية من طرف آخر، وأوافق على حذف الكورس وإيقاف أرباحه فورًا إذا ثبت خلاف ذلك.';
const String kIpDeclarationCheckboxLabel = 'أقر بكل ما سبق وأتحمل مسؤوليته';

/// أقصى مدة صلاحية للكورس: 24 شهرًا (مفيش «مدى الحياة»).
const int kMaxValidityMonths = 24;

class CreateCourseScreen extends StatefulWidget {
  const CreateCourseScreen({super.key, this.previewPricing});
  /// جدول شرائح الكورس جاهز للقطات/الاختبارات بدون شبكة.
  final CoursePricing? previewPricing;
  @override
  State<CreateCourseScreen> createState() => _CreateCourseScreenState();
}

class _CreateCourseScreenState extends State<CreateCourseScreen> {
  /// A-07: سطح التشغيل (mobile_tablet / mobile_tablet_desktop) — صاحب الكورس بيحدده،
  /// والقيمة بتتحفظ على مستند الكورس (`desktop_playback`) مع باقي الحقول.
  PlaybackPolicy _playback = PlaybackPolicy.mobileTablet;
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _price = TextEditingController(text: '0');
  final _validityValue = TextEditingController(text: '6');
  bool _ipAccepted = false;
  CategorySelection _choice = const CategorySelection();
  File? _cover;
  String _coverName = 'cover.jpg';
  final List<_LessonDraft> _lessons = [_LessonDraft()];
  QuizDraft? _finalExam;
  bool _busy = false;
  String _status = '';
  double _progress = 0;

  /// شرائح سعة المحتوى وأرضياتها من getCoursePricing.
  CoursePricing? _pricing;
  bool _pricingLoading = true;
  String _tierId = '';

  @override
  void initState() {
    super.initState();
    final preview = widget.previewPricing;
    if (preview != null) {
      _pricing = preview;
      _pricingLoading = false;
    } else {
      _loadPricing();
    }
  }

  Future<void> _loadPricing() async {
    try {
      final p = await PricingService.instance.coursePricing();
      if (!mounted) return;
      setState(() {
        _pricing = p;
        _pricingLoading = false;
      });
    } catch (e) {
      debugPrint('getCoursePricing (بدون courseId) فشل: $e');
      if (mounted) setState(() => _pricingLoading = false);
    }
  }

  CourseTier? get _tier {
    final p = _pricing;
    if (p == null || _tierId.isEmpty) return null;
    return p.tierById(_tierId);
  }

  /// AND-17: الحجم الكلي للملفات المختارة — الشريحة بتتحدد من شرائح السيرفر
  /// على الحجم ده، ومفيش اختيار يدوي.
  int _totalBytes = 0;
  bool _totalsBusy = false;

  /// A-10: الأرقام النهائية (الحجم والمدة والعدّادات وشريحة السعة وأقل سعر)
  /// بتيجي من السيرفر بعد ما المسودة تتحفظ. الحساب المحلي معاينة حية بس.
  String? _courseId;
  Map<String, dynamic>? _serverStats;
  bool _statsBusy = false;

  Future<void> _recalcTotals() async {
    var bytes = 0;
    for (final l in _lessons) {
      final f = l.video;
      if (f == null) continue;
      try {
        bytes += await f.length();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _totalBytes = bytes;
      final p = _pricing;
      if (p == null) return;
      CourseTier? chosen;
      for (final t in p.tiers) {
        if (bytes <= t.gb * 1024 * 1024 * 1024) {
          chosen = t;
          break;
        }
      }
      final id = chosen?.id ?? (p.tiers.isEmpty ? '' : p.tiers.last.id);
      if (id.isNotEmpty && id != _tierId) {
        _tierId = id;
        final floor = _tier?.floor;
        final current = double.tryParse(_price.text.trim());
        if (floor != null && (current == null || current < floor)) _price.text = '$floor';
      }
    });
  }

  /// A-10: قراءة الأرقام من السيرفر بعد حفظ المسودة.
  /// getCoursePricing بيرجع نفس عدّادات getCourseContentStats + شريحة السعة + أقل سعر.
  Future<bool> _fetchServerStats(String courseId) async {
    setState(() => _statsBusy = true);
    try {
      final res = await _fn
          .httpsCallable('getCoursePricing')
          .call<Map<String, dynamic>>({'courseId': courseId});
      final data = Map<String, dynamic>.from(res.data);
      if (!mounted) return false;
      setState(() {
        _courseId = courseId;
        _serverStats = data;
        final tier = data['capacityTier'];
        if (tier is Map && (tier['id'] ?? '').toString().isNotEmpty) {
          _tierId = tier['id'].toString();
        }
      });
      if (data['overCapacity'] == true) {
        _toast('حجم المحتوى أكبر من أقصى شريحة سعة. اتحفظت المسودة — قلّل المحتوى قبل الإرسال.');
        return false;
      }
      final minPrice = (data['minPrice'] as num?)?.toDouble();
      final price = double.tryParse(_price.text.trim()) ?? 0;
      if (minPrice != null && minPrice > 0 && price < minPrice) {
        _toast('سعر الكورس أقل من الحد الأدنى لشريحة السعة (${minPrice.toStringAsFixed(0)} جنيه). اتحفظت المسودة — عدّل السعر قبل الإرسال.');
        return false;
      }
      return true;
    } on FirebaseFunctionsException catch (e) {
      debugPrint('getCoursePricing (بعد حفظ المسودة) فشل: ${e.code} ${e.message}');
      if (mounted) _toast('اتحفظت المسودة، لكن قراءة الأرقام من السيرفر فشلت: ${e.message ?? e.code}');
      return true; // المسودة اتحفظت — منمنعش الإرسال بسبب قراءة الأرقام
    } catch (e) {
      debugPrint('getCoursePricing (بعد حفظ المسودة) فشل: $e');
      if (mounted) _toast('اتحفظت المسودة، لكن قراءة الأرقام من السيرفر فشلت: $e');
      return true;
    } finally {
      if (mounted) setState(() => _statsBusy = false);
    }
  }

  String get _totalLabel {
    final s = _serverStats;
    if (s != null) {
      final bytes = (s['bytes'] as num?)?.toDouble() ?? 0;
      final mins = (s['minutes'] as num?)?.toDouble() ?? 0;
      final gb = bytes / (1024 * 1024 * 1024);
      final mb = bytes / (1024 * 1024);
      final size = bytes <= 0
          ? '—'
          : (gb >= 1 ? '${gb.toStringAsFixed(2)} جيجا' : '${mb.toStringAsFixed(0)} ميجا');
      return 'من السيرفر: $size · ${mins.toStringAsFixed(0)} دقيقة · ${(s['videoCount'] ?? 0)} فيديو';
    }
    if (_totalBytes <= 0) return 'الحجم الكلي (تقديري): —';
    final gb = _totalBytes / (1024 * 1024 * 1024);
    final mb = _totalBytes / (1024 * 1024);
    return 'الحجم الكلي (تقديري): ${gb >= 1 ? '${gb.toStringAsFixed(2)} جيجا' : '${mb.toStringAsFixed(0)} ميجا'}';
  }

  FirebaseFunctions get _fn => FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<void> _pickCover() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image);
    final f = r?.files.single;
    if (f?.path == null) return;
    setState(() {
      _cover = File(f!.path!);
      _coverName = f.name;
    });
  }

  Future<void> _pickVideo(_LessonDraft l) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    final f = r?.files.single;
    if (f?.path == null) return;
    setState(() {
      l.video = File(f!.path!);
      l.videoName = f.name;
      if (l.title.text.trim().isEmpty) l.title.text = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    });
  }

  Future<void> _pickPdf(_LessonDraft l) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    final f = r?.files.single;
    if (f?.path == null) return;
    final size = File(f!.path!).lengthSync();
    if (size > 50 * 1024 * 1024) {
      _toast('الحد الأقصى لحجم ملف PDF هو 50 ميجا');
      return;
    }
    setState(() {
      l.pdf = File(f.path!);
      l.pdfName = f.name;
    });
  }

  /// اختبار خفيف بعد درس معيّن (يُحفظ بعد إنشاء الكورس لأنه يحتاج معرّف الدرس).
  Future<void> _editLessonQuiz(int i) async {
    final l = _lessons[i];
    final draft = l.quiz ?? QuizDraft(placement: 'mid');
    final res = await Navigator.of(context).push<QuizDraft>(MaterialPageRoute(builder: (_) => QuizEditorScreen(draft: draft)));
    if (res != null) setState(() => l.quiz = res);
  }

  /// الاختبار النهائي: نسبة النجاح 50% و3 محاولات وقفل 7 أيام كافتراضي.
  Future<void> _editFinalExam() async {
    final draft = _finalExam ?? QuizDraft(placement: 'final', passPercent: 50, attemptsAllowed: 3, lockDays: 7);
    final res = await Navigator.of(context).push<QuizDraft>(MaterialPageRoute(builder: (_) => QuizEditorScreen(draft: draft)));
    if (res != null) setState(() => _finalExam = res);
  }

  /// رفع صور الأسئلة على مسار الكورس قبل حفظ الاختبار، وإرجاع imageKey لكل سؤال.
  Future<void> _uploadQuizImages(String courseId, QuizDraft draft) async {
    for (final q in draft.questions) {
      if (q.image == null || q.imageKey.isNotEmpty) continue;
      final size = q.image!.lengthSync();
      final up = await _fn.httpsCallable('createQuizImageUploadUrl').call<Map<String, dynamic>>({
        'courseId': courseId,
        'fileName': q.imageName.isEmpty ? 'question.jpg' : q.imageName,
        'contentType': _ctype(q.imageName, video: false),
        'size': size,
      });
      final putUrl = (up.data['url'] ?? '').toString();
      if (putUrl.isEmpty) throw Exception('رابط رفع الصورة غير مكتمل');
      await R2Uploader.put(url: putUrl, file: q.image!, contentType: _ctype(q.imageName, video: false));
      q.imageKey = (up.data['key'] ?? '').toString();
    }
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  String _ctype(String name, {required bool video}) {
    final n = name.toLowerCase();
    if (video) return n.endsWith('.mov') ? 'video/quicktime' : 'video/mp4';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  Future<Map<String, dynamic>> _upload({required String courseId, required String kind, required File file, required String name, required String contentType, int lessonNumber = 0}) async {
    final res = await _fn.httpsCallable('createR2UploadUrl').call<Map<String, dynamic>>({
      'courseId': courseId, 'kind': kind, 'fileName': name, 'contentType': contentType, 'lessonNumber': lessonNumber,
    });
    final url = (res.data['url'] ?? '').toString();
    if (url.isEmpty) throw Exception('رابط الرفع غير مكتمل');
    await R2Uploader.put(url: url, file: file, contentType: contentType, onProgress: (p) => setState(() => _progress = p));
    return Map<String, dynamic>.from(res.data);
  }

  /// SHR-37: الكورس بيتحفظ «مسودة» افتراضيًا، و«إرسال للمراجعة» بينادي
  /// submitForReview بعد الحفظ. أي تعديل بعد كده بيرجّعه pending على السيرفر.
  Future<void> _submit({bool sendForReview = false}) async {
    // وضع رؤية الإدارة: مفيش إنشاء محتوى.
    if (!await AdminViewModeService.instance.guard(context)) return;
    if (!mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (!await ensureIdentityVerified(context, what: 'ترفع كورس')) return;
    if (!mounted) return;
    final price = double.tryParse(_price.text.trim());
    if (_title.text.trim().length < 4) return _toast('اكتب عنوان الكورس');
    if (_desc.text.trim().length < 10) return _toast('اكتب وصفًا للكورس');
    if (price == null || price < 0) return _toast('السعر غير صحيح');
    // الشرائح بتيجي من `getCoursePricing` وبتتطلب `courseId`، والكورس لسه مش
    // موجود قبل الحفظ. فلو مش متاحة هنا بنكمّل، والسيرفر هو اللي يتحقق من
    // الشريحة وأقل سعر بعد ما المسودة تتحفظ (تحت في _fetchServerStats).
    final pricing = _pricing;
    final tier = _tier;
    if (pricing != null && tier != null && price < tier.floor) {
      // نص السيرفر الجاهز بالرقم اللي جاي من جدول الأسعار
      return _toast(pricing.text('belowFloor').replaceAll('{price}', '${tier.floor}'));
    }
    if (price <= 0) return _toast('اكتب سعر الكورس');
    final vv = int.tryParse(_validityValue.text.trim());
    if (vv == null || vv < 1 || vv > kMaxValidityMonths) return _toast('مدة الصلاحية من 1 إلى 24 شهرًا');
    if (!_ipAccepted) return _toast('لازم توافق على إقرار الملكية الفكرية قبل الإرسال');
    if (!_choice.isComplete) return _toast('اختر قسم الكورس');
    if (_cover == null) return _toast('اختر صورة غلاف للكورس');
    final lessons = _lessons.where((l) => l.video != null).toList();
    if (lessons.isEmpty) return _toast('أضف درسًا واحدًا على الأقل مع فيديو');
    if (lessons.any((l) => l.title.text.trim().isEmpty)) return _toast('اكتب عنوانًا لكل درس');

    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      final db = FirebaseFirestore.instance;
      final ref = db.collection('courses').doc();
      setState(() => _status = 'رفع صورة الغلاف...');
      final cover = await _upload(courseId: ref.id, kind: 'cover', file: _cover!, name: _coverName, contentType: _ctype(_coverName, video: false));
      final lessonDocs = <Map<String, dynamic>>[];
      for (var i = 0; i < lessons.length; i++) {
        final l = lessons[i];
        setState(() {
          _status = 'رفع الدرس ${i + 1} من ${lessons.length}...';
          _progress = 0;
        });
        final up = await _upload(courseId: ref.id, kind: 'lesson', file: l.video!, name: l.videoName, contentType: _ctype(l.videoName, video: true), lessonNumber: i + 1);
        lessonDocs.add({
          'title': l.title.text.trim(),
          'order': i + 1,
          'r2Key': up['key'],
          'isFreePreview': i == 0 && l.freePreview, // المعاينة المجانية للدرس الأول فقط (كما في الويب)
          'createdAt': DateTime.now().toIso8601String(),
        });
      }
      setState(() => _status = 'حفظ الكورس...');
      // لو الشرائح مكانتش متاحة قبل الحفظ، منكتبش شريحة غلط — السيرفر بيحددها
      // من المحتوى بعد الحفظ (تحت) ونكتبها على المسودة.
      Map<String, dynamic> tierFields = const {};
      if (tier != null) tierFields = {'capacityTier': tier.id, 'capacityGb': tier.gb};
      await ref.set({
        'title': _title.text.trim(),
        'description': _desc.text.trim(),
        'price': price,
        ...tierFields,
        // مفيش «مدى الحياة»: أقصى مدة 24 شهرًا، والوحدة شهر دايمًا.
        'lifetime': false,
        'validityValue': vv,
        'validityUnit': 'month',
        'ipDeclaration': {
          'accepted': true,
          'acceptedBy': user.uid,
          'acceptedAt': DateTime.now().toIso8601String(),
          'version': kIpDeclarationVersion,
          'text': kIpDeclarationText,
        },
        'ipDeclarationVersion': kIpDeclarationVersion,
        ..._choice.toFields(),
        'thumbnailUrl': cover['token'] ?? cover['key'],
        'coverKey': cover['key'],
        'desktop_playback': playbackPolicyValue(_playback),
        'instructorId': user.uid,
        'ownerUid': user.uid,
        'instructorName': user.displayName ?? '',
        'lessonsCount': lessonDocs.length,
        // reviewStatus هو الحقل الحاكم دلوقتي: الكورس الجديد مسودة لحد ما صاحبه
        // يبعته للمراجعة (submitForReview) من لوحة المفهم. status مرآة للتوافق.
        'reviewStatus': 'draft',
        'status': 'draft',
        'sellingPaused': false,
        'createdAt': DateTime.now().toIso8601String(),
      });
      final batch = db.batch();
      for (var i = 0; i < lessonDocs.length; i++) {
        batch.set(ref.collection('lessons').doc('lesson_${(i + 1).toString().padLeft(2, '0')}'), lessonDocs[i]);
      }
      await batch.commit();

      // A-10: المسودة اتحفظت — الأرقام النهائية بتتقري من السيرفر، والحساب المحلي
      // معاينة بس. لو السيرفر رفض السعر/السعة بنوقف هنا والمسودة محفوظة.
      setState(() => _status = 'قراءة الأرقام من السيرفر...');
      final statsOk = await _fetchServerStats(ref.id);
      if (!statsOk) {
        if (!mounted) return;
        context.pop();
        return;
      }
      // A-10: السيرفر هو مصدر شريحة السعة. لو اخترناها قبل الحفظ خلاص، ولو
      // مكانتش متاحة (الشرائح بتتطلب courseId) بناخدها من رد السيرفر ونكتبها.
      if (tier == null) {
        final cap = _serverStats?['capacityTier'];
        if (cap is Map && (cap['id'] ?? '').toString().isNotEmpty) {
          await ref.update({
            'capacityTier': cap['id'].toString(),
            'capacityGb': cap['gb'],
          });
          if (mounted) setState(() => _tierId = cap['id'].toString());
        }
      }

      String lessonDocId(int i) => 'lesson_${(i + 1).toString().padLeft(2, '0')}';

      // ملفات PDF مع الدروس (اختيارية) — تُرفع وتُسجَّل مربوطة بالدرس
      for (var i = 0; i < lessons.length; i++) {
        final l = lessons[i];
        if (l.pdf == null) continue;
        setState(() {
          _status = 'رفع ملف الدرس ${i + 1}...';
          _progress = 0;
        });
        try {
          final up = await _fn.httpsCallable('createCourseFileUploadUrl').call<Map<String, dynamic>>({
            'courseId': ref.id,
            'fileName': l.pdfName,
            'contentType': 'application/pdf',
            'size': l.pdf!.lengthSync(),
            'lessonId': lessonDocId(i),
          });
          final putUrl = (up.data['url'] ?? '').toString();
          if (putUrl.isEmpty) throw Exception('رابط رفع الملف غير مكتمل');
          await R2Uploader.put(url: putUrl, file: l.pdf!, contentType: 'application/pdf', onProgress: (p) => setState(() => _progress = p));
          await _fn.httpsCallable('registerCourseFile').call<Map<String, dynamic>>({
            'courseId': ref.id,
            'key': up.data['key'],
            'title': '${l.title.text.trim()} — ملزمة',
            'size': l.pdf!.lengthSync(),
            'contentType': 'application/pdf',
            'lessonId': lessonDocId(i),
          });
        } catch (e) {
          if (mounted) _toast('تعذر رفع ملف الدرس ${i + 1}: ${e is FirebaseFunctionsException ? (e.message ?? e.code) : e}');
        }
      }

      // الاختبارات: اختبار خفيف بعد كل درس اختاره المُفهم + الاختبار النهائي
      setState(() {
        _status = 'حفظ الاختبارات...';
        _progress = 0;
      });
      try {
        for (var i = 0; i < lessons.length; i++) {
          final q = lessons[i].quiz;
          if (q == null) continue;
          q.afterLessonId = lessonDocId(i);
          await _uploadQuizImages(ref.id, q);
          await _fn.httpsCallable('createCourseQuiz').call<Map<String, dynamic>>(q.toPayload(ref.id));
        }
        if (_finalExam != null) {
          await _uploadQuizImages(ref.id, _finalExam!);
          await _fn.httpsCallable('createCourseQuiz').call<Map<String, dynamic>>(_finalExam!.toPayload(ref.id));
        }
      } catch (e) {
        if (mounted) _toast('اتحفظ الكورس لكن تعذر حفظ الاختبارات: ${e is FirebaseFunctionsException ? (e.message ?? e.code) : e}');
      }
      if (sendForReview) {
        setState(() => _status = 'إرسال للمراجعة...');
        try {
          await _fn.httpsCallable('submitCourseForReview').call<Map<String, dynamic>>({'courseId': ref.id});
        } catch (e) {
          if (mounted) {
            _toast('اتحفظت المسودة، لكن الإرسال للمراجعة فشل: ${e is FirebaseFunctionsException ? (e.message ?? e.code) : e}');
          }
          if (!mounted) return;
          context.pop();
          return;
        }
      }
      if (!mounted) return;
      _toast(sendForReview ? 'تم إرسال الكورس للمراجعة، وسيظهر بعد اعتماد الإدارة' : 'اتحفظ الكورس كمسودة — تقدر ترسله للمراجعة من «كورساتي»');
      context.pop();
    } catch (e) {
      if (mounted && await showIdentityRequiredIfNeeded(context, e, deniedCounts: true)) return;
      if (mounted) _toast('تعذر إنشاء الكورس: ${e is FirebaseFunctionsException ? (e.message ?? e.code) : e}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('إضافة كورس جديد')),
        body: _busy
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_status, style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 14),
                    LinearProgressIndicator(value: _progress == 0 ? null : _progress, minHeight: 8),
                    const SizedBox(height: 8),
                    Text('${(_progress * 100).round()}%'),
                    const SizedBox(height: 12),
                    const Text('لا تغلق التطبيق أثناء الرفع', style: TextStyle(color: AppColors.muted)),
                  ]),
                ),
              )
            : ListView(padding: const EdgeInsets.all(16), children: [
                TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان الكورس')),
                const SizedBox(height: 12),
                TextField(controller: _desc, maxLines: 4, decoration: const InputDecoration(labelText: 'وصف الكورس')),
                const SizedBox(height: 12),
                if (_pricingLoading)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                else if (_pricing == null)
                  Row(children: [
                    const Expanded(
                      child: Text(
                        'شرائح السعة وأقل سعر بيتحددوا من السيرفر بعد حفظ المسودة — كمّل عادي.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ),
                    TextButton(onPressed: _loadPricing, child: const Text('إعادة المحاولة')),
                  ])
                else ...[
                  Text(_pricing!.sectionTitle, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  // AND-17: الشرائح معروضة للعلم بس — الشريحة بتتحدد من الحجم الكلي.
                  for (final t in _pricing!.tiers)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        t.id == _tierId ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: t.id == _tierId ? AppColors.primary : AppColors.muted,
                      ),
                      title: Text(t.label),
                      subtitle: Text(t.floorLine, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    ),
                  if (_pricing!.commissionLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(_pricing!.commissionLine, style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6)),
                  ],
                  const SizedBox(height: 8),
                ],
                TextField(controller: _price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'السعر (ج.م)', helperText: _tier == null ? 'اختر سعة الكورس أولا' : _tier!.floorLine)),
                const SizedBox(height: 12),
                TextField(
                  controller: _validityValue,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'مدة صلاحية الكورس بالشهور (1 - 24)',
                    helperText: 'أقصى مدة 24 شهرًا — مفيش صلاحية مدى الحياة.',
                  ),
                ),
                const SizedBox(height: 12),
                CategorySelect(value: _choice, onChanged: (c) => setState(() => _choice = c)),
                OutlinedButton.icon(
                  onPressed: _pickCover,
                  icon: const Icon(Icons.image_outlined),
                  label: Text(_cover == null ? 'اختيار صورة الغلاف' : 'الغلاف: $_coverName'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
                const SizedBox(height: 18),
                const Text('الدروس', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 8),
                for (var i = 0; i < _lessons.length; i++) _lessonCard(i),
                OutlinedButton.icon(
                  onPressed: _lessons.length >= 110 ? null : () => setState(() => _lessons.add(_LessonDraft())),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة درس'),
                ),
                const SizedBox(height: 18),
                const Text('الاختبار النهائي', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.workspace_premium_outlined),
                    title: Text(_finalExam == null ? 'مفيش اختبار نهائي بعد' : (_finalExam!.title.text.trim().isEmpty ? 'الاختبار النهائي' : _finalExam!.title.text.trim())),
                    subtitle: Text(
                      _finalExam == null
                          ? 'إلزامي لإصدار الشهادة: نسبة نجاح 50% و3 محاولات وقفل 7 أيام.'
                          : '${_finalExam!.questions.length} سؤال • النجاح ${_finalExam!.passPercent.round()}% • ${_finalExam!.attemptsAllowed} محاولات • قفل ${_finalExam!.lockDays} يوم',
                    ),
                    trailing: TextButton(onPressed: _editFinalExam, child: Text(_finalExam == null ? 'إضافة' : 'تعديل')),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text(kIpDeclarationText, style: TextStyle(fontSize: 12.5, height: 1.7, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _ipAccepted,
                      onChanged: (v) => setState(() => _ipAccepted = v ?? false),
                      title: const Text(kIpDeclarationCheckboxLabel, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                // AND-17: الحجم الكلي والشريحة المحددة من السيرفر قبل الإرسال.
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(_totalLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                    TextButton(
                      onPressed: _totalsBusy
                          ? null
                          : () async {
                              setState(() => _totalsBusy = true);
                              await _recalcTotals();
                              if (mounted) setState(() => _totalsBusy = false);
                            },
                      child: const Text('احسب الحجم'),
                    ),
                    // A-10: بعد ما المسودة تتحفظ، الأرقام بتتقرا من السيرفر تاني.
                    if (_courseId != null)
                      TextButton(
                        onPressed: _statsBusy ? null : () => _fetchServerStats(_courseId!),
                        child: Text(_statsBusy ? 'بيقرأ…' : 'الأرقام من السيرفر'),
                      ),
                  ]),
                ),
                // A-10: بعد ما المسودة تتحفظ، الأرقام اللي بتتعرض جاية من السيرفر.
                if (_courseId != null) ...[
                  CourseContentStats(courseId: _courseId!),
                  const SizedBox(height: 14),
                ],
                // A-07: مفتاح تشغيل الفيديو — نفس البلوك ونفس النص، والقيمة بتتحفظ مع الكورس.
                DesktopPlaybackKey(
                  scope: DesktopKeyScope.course,
                  value: _playback,
                  onChanged: (v) => setState(() => _playback = v),
                ),
                const SizedBox(height: 14),
                // SHR-37: زرين — مسودة، وإرسال للمراجعة.
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _ipAccepted ? () => _submit() : null,
                      child: const Text('حفظ كمسودة'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _ipAccepted ? () => _submit(sendForReview: true) : null,
                      child: const Text('إرسال للمراجعة'),
                    ),
                  ),
                ]),
              ]),
      ),
    );
  }

  Widget _lessonCard(int i) {
    final l = _lessons[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('الدرس ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900)),
            const Spacer(),
            if (_lessons.length > 1) IconButton(onPressed: () => setState(() => _lessons.removeAt(i)), icon: const Icon(Icons.delete_outline, color: Colors.red)),
          ]),
          TextField(controller: l.title, decoration: const InputDecoration(labelText: 'عنوان الدرس')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _pickVideo(l),
            icon: const Icon(Icons.video_file_outlined),
            label: Text(l.video == null ? 'اختيار الفيديو' : l.videoName, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _pickPdf(l),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(l.pdf == null ? 'إضافة ملف PDF للدرس (اختياري)' : 'PDF: ${l.pdfName}', overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _editLessonQuiz(i),
                icon: const Icon(Icons.quiz_outlined, size: 18),
                label: Text(l.quiz == null ? 'إضافة اختبار خفيف' : 'تعديل الاختبار', style: const TextStyle(fontSize: 12.5)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _lessons.length >= 110 ? null : () => setState(() => _lessons.insert(i + 1, _LessonDraft())),
                icon: const Icon(Icons.playlist_add, size: 18),
                label: const Text('إضافة الدرس التالي', style: TextStyle(fontSize: 12.5)),
              ),
            ),
          ]),
          if (l.quiz != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('اختبار بعد الدرس: ${l.quiz!.questions.length} سؤال • النجاح ${l.quiz!.passPercent.round()}%',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w700)),
            ),
          if (i == 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: l.freePreview,
              onChanged: (v) => setState(() => l.freePreview = v),
              title: const Text('معاينة مجانية'),
              subtitle: const Text('تُفتح على الويب للجميع؛ باقي الدروس تُفتح في التطبيق فقط'),
            ),
        ]),
      ),
    );
  }
}
