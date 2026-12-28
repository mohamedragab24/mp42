import 'dart:math' as math;
import 'package:flutter/material.dart';

/// العلامة المائية (ملف ٣ §4.3).
///
/// - علامة متحركة باسم المشاهد ورقمه فوق الفيديو، بتتحرك بين مواضع محسوبة كل
///   ٢٠ إلى ٣٠ ثانية.
/// - نسخة صغيرة ثابتة في ركن الشاشة، عشان لقطة واحدة تفضل مربوطة بالحساب.
/// - الرقم بيظهر مقنّع (0100••••685)، والقيمة الكاملة بتتسجل في سجل التصريح
///   على السيرفر — مش في الواجهة ومش في الملف.
class SessionWatermark {
  /// اسم المشاهد كما هو على الحساب.
  final String viewerName;

  /// رقم الموبايل الكامل — بيتحوّل لمقنّع في العرض، وبيتبعت للسيرفر في
  /// سجل التصريح بس.
  final String fullPhone;

  /// مواضع العلامة المتحركة (نسب من عرض/ارتفاع الإطار، 0..1).
  static const List<Offset> positions = <Offset>[
    Offset(0.08, 0.12),
    Offset(0.92, 0.12),
    Offset(0.08, 0.86),
    Offset(0.92, 0.86),
    Offset(0.50, 0.50),
    Offset(0.08, 0.50),
    Offset(0.92, 0.50),
  ];

  /// بين ٢٠ و٣٠ ثانية بين كل موضع والتاني (§4.3).
  static const Duration moveEvery = Duration(seconds: 25);

  const SessionWatermark({required this.viewerName, required this.fullPhone});

  /// 0100••••685 — أول ٤ وأخر ٣ أرقام، والباقي نقط (§4.3).
  static String mask(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length <= 7) return digits;
    final head = digits.substring(0, 4);
    final tail = digits.substring(digits.length - 3);
    return '$head••••$tail';
  }

  String get maskedPhone => mask(fullPhone);

  /// الموضع الحالي حسب الزمن المنقضي من بداية الجلسة.
  Offset positionAt(Duration elapsed) {
    final step = moveEvery.inMilliseconds;
    final index = (elapsed.inMilliseconds ~/ step) % positions.length;
    return positions[index];
  }

  /// نص العلامة المتحركة: الاسم + الرقم المقنّع.
  String get label => '$viewerName — $maskedPhone';

  /// البيانات اللي بتتبعت للسيرفر في سجل التصريح: القيمة الكاملة هنا بس.
  Map<String, dynamic> toAuthorizationLog() => <String, dynamic>{
        'viewerName': viewerName,
        'viewerPhone': fullPhone,
        'shownAs': maskedPhone,
      };
}

/// الطبقة اللي بتترسم فوق الفيديو: العلامة المتحركة + النسخة الثابتة في الركن.
class SessionWatermarkOverlay extends StatefulWidget {
  final SessionWatermark watermark;
  final DateTime startedAt;

  /// حجم الإطار اللي العلامة بتتحرك جواه (الفيديو)، مش الشاشة كلها.
  final Size frameSize;

  const SessionWatermarkOverlay({
    super.key,
    required this.watermark,
    required this.startedAt,
    required this.frameSize,
  });

  @override
  State<SessionWatermarkOverlay> createState() => _SessionWatermarkOverlayState();
}

class _SessionWatermarkOverlayState extends State<SessionWatermarkOverlay> {
  late Duration _elapsed;

  @override
  void initState() {
    super.initState();
    _elapsed = DateTime.now().difference(widget.startedAt);
  }

  @override
  Widget build(BuildContext context) {
    // موضع جديد كل ٢٥ ثانية: إعادة بناء على نفس الإيقاع، من غير مؤقت منفصل.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final now = DateTime.now().difference(widget.startedAt);
        if ((now.inMilliseconds ~/ SessionWatermark.moveEvery.inMilliseconds) !=
            (_elapsed.inMilliseconds ~/ SessionWatermark.moveEvery.inMilliseconds)) {
          _elapsed = now;
        }
        final pos = widget.watermark.positionAt(now);
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final label = widget.watermark.label;

        return IgnorePointer(
          child: Stack(
            children: <Widget>[
              // العلامة المتحركة: بتتحرك بين مواضع محسوبة كل ٢٥ ثانية.
              Positioned(
                left: (pos.dx * w).clamp(0, math.max(0, w - 200)),
                top: (pos.dy * h).clamp(0, math.max(0, h - 24)),
                child: _chip(label, 14),
              ),
              // نسخة صغيرة ثابتة في الركن السفلي، عشان أي لقطة تفضل مربوطة بالحساب.
              Positioned(
                left: 8,
                bottom: 8,
                child: _chip(label, 10),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _chip(String text, double size) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.35),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white.withOpacity(0.85),
            fontSize: size,
          ),
        ),
      );
}
