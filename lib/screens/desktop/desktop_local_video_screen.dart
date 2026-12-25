import 'dart:io';

import 'package:flutter/material.dart';

import '../../desktop/desktop_video_surface.dart';

/// W-69 / W-40: تشغيل الفيديو المحفوظ أوفلاين على ويندوز.
///
/// الشاشة القديمة (`LocalVideoScreen`) بتستخدم `VideoPlayerController.file`،
/// و`video_player` مالوش تنفيذ على ويندوز — فالفيديو ماكانش بيفتح لما النت يقطع.
/// هنا بنستخدم نفس سطح الفيديو الموحّد (`DesktopVideoSurface`) اللي شغال على
/// media_kit مع ملف محلي.
class DesktopLocalVideoScreen extends StatefulWidget {
  const DesktopLocalVideoScreen({super.key, required this.title, required this.filePath});

  final String title;
  final String filePath;

  @override
  State<DesktopLocalVideoScreen> createState() => _DesktopLocalVideoScreenState();
}

class _DesktopLocalVideoScreenState extends State<DesktopLocalVideoScreen> {
  bool _checked = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final f = File(widget.filePath);
      if (!await f.exists()) {
        if (mounted) setState(() {
          _checked = true;
          _error = 'الملف مش موجود على الجهاز. نزّله تاني من الدرس.';
        });
        return;
      }
    } catch (e) {
      if (mounted) setState(() {
        _checked = true;
        _error = 'تعذّر قراءة الملف المحلي: $e';
      });
      return;
    }
    if (mounted) setState(() => _checked = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title), centerTitle: true),
      body: Builder(builder: (context) {
        if (!_checked) return const Center(child: CircularProgressIndicator(color: Colors.white));
        if (_error != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('رجوع'),
                ),
              ]),
            ),
          );
        }
        return DesktopVideoSurface(
          kind: 'course',
          title: widget.title,
          url: widget.filePath,
          onClose: () => Navigator.of(context).maybePop(),
        );
      }),
    );
  }
}
