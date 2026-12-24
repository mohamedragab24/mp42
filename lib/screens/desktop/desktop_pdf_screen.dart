// عارض PDF على ويندوز: بيجيب الرابط الموقّع من getCourseFileUrl (نفس مسار
// «ملفات الكورس»)، بينزّل الملف في temp، ويعرضه بـpdfx، وفوق الصفحة علامة
// مائية متحركة فيها اسم الطالب ورقمه التعريفي (زي الويب والموبايل).
// الملف المؤقت بيتشال أول ما الشاشة تتقفل.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';

import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/moving_watermark.dart';

class DesktopPdfScreen extends StatefulWidget {
  const DesktopPdfScreen({
    super.key,
    required this.courseId,
    required this.fileId,
    this.title = 'ملف الكورس',
    this.kind = 'course',
    this.signedUrl = '',
  });

  final String courseId;
  final String fileId;
  final String title;

  /// course | group — بيحدد دالة الرابط الموقّع.
  final String kind;

  /// رابط موقّع جاهز (ملفات المجموعات بتيجي من getGroupMediaUrl).
  final String signedUrl;

  @override
  State<DesktopPdfScreen> createState() => _DesktopPdfScreenState();
}

class _DesktopPdfScreenState extends State<DesktopPdfScreen> {
  final _actions = DesktopActionsService.instance;

  PdfControllerPinch? _controller;
  File? _temp;
  bool _loading = true;
  String? _error;
  String _who = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var url = widget.signedUrl;
      if (url.isEmpty) {
        final r = await _actions.call('getCourseFileUrl', {'courseId': widget.courseId, 'fileId': widget.fileId});
        url = (r['url'] ?? '').toString();
      }
      if (url.isEmpty) throw Exception('الرابط مش متاح دلوقتي. حاول تاني.');

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/fahemt-${widget.fileId}.pdf');
      final res = await http.get(Uri.parse(url));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('تعذّر تنزيل الملف (${res.statusCode}).');
      }
      await file.writeAsBytes(res.bodyBytes, flush: true);

      // اسم الطالب + رقمه التعريفي للعلامة المائية (بأحسن جهد، من ملخص الحساب).
      try {
        final b = await DesktopApiService().bootstrap(await DesktopApiService().token());
        final name = (b['name'] ?? b['displayName'] ?? b['fullName'] ?? '').toString().trim();
        final pid = (b['publicId'] ?? b['publicID'] ?? '').toString().trim();
        _who = [name, if (pid.isNotEmpty) '#$pid'].where((e) => e.isNotEmpty).join(' ');
      } catch (_) {
        // من غير بيانات الحساب: العلامة بتعرض اللي هو معروف أصلًا.
      }

      final controller = PdfControllerPinch(document: PdfDocument.openFile(file.path));
      if (!mounted) {
        controller.dispose();
        try {
          await file.delete();
        } catch (_) {}
        return;
      }
      setState(() {
        _temp = file;
        _controller = controller;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DesktopApiException ? e.message : 'تعذّر فتح الملف: $e';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    // مفيش نسخة تفضل على الديسك بعد القفل.
    final t = _temp;
    if (t != null) {
      t.delete().catchError((Object _) => t);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), centerTitle: true),
      backgroundColor: const Color(0xFF2A2A2A),
      body: Builder(builder: (context) {
        if (_loading) {
          return const Center(child: CircularProgressIndicator(color: Colors.white));
        }
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                const SizedBox(height: 12),
                FilledButton(onPressed: _start, child: const Text('إعادة المحاولة')),
              ]),
            ),
          );
        }
        return Stack(children: [
          Positioned.fill(
            child: PdfViewPinch(
              controller: _controller!,
              backgroundDecoration: const BoxDecoration(color: Color(0xFF2A2A2A)),
            ),
          ),
          // العلامة المائية فوق الصفحة، مش بتلتقط أي لمس فالسكرول شغال عادي.
          Positioned.fill(
            child: IgnorePointer(
              child: MovingWatermark(extra: _who, copies: 4, fontSize: 11, color: AppColors.paper.withValues(alpha: 0.42)),
            ),
          ),
        ]);
      }),
    );
  }
}
