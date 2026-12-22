import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// سطح التشغيل (ملف ٢ — تطبيق الموبايل والتابلت، بند ٢ و٣ و٤).
/// القيمة بتتقرأ من السيرفر (desktop_playback) وما بتتحسبش في التطبيق.
enum PlaybackPolicy { mobileTablet, mobileTabletDesktop }

PlaybackPolicy playbackPolicyFrom(String? raw) =>
    raw == 'mobile_tablet_desktop' ? PlaybackPolicy.mobileTabletDesktop : PlaybackPolicy.mobileTablet;

String playbackPolicyValue(PlaybackPolicy p) =>
    p == PlaybackPolicy.mobileTabletDesktop ? 'mobile_tablet_desktop' : 'mobile_tablet';

/// الشاشة اللي البلوك ظاهر فيها — النصوص بتختلف بحسبها (بند ٤).
enum DesktopKeyScope { request, offer, course, group }

/// بلوك المفتاح: نفس البلوك ونفس النصوص في الشاشات الأربع، بنفس ترتيب الويب.
/// التنبيه ظاهر دايمًا (مش مستخبي ورا فتح المفتاح)، ولونه كهرماني، وبيتقوّى لما المفتاح يتفتح.
class DesktopPlaybackKey extends StatelessWidget {
  const DesktopPlaybackKey({
    super.key,
    required this.scope,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.lockedNote,
  });

  final DesktopKeyScope scope;
  final PlaybackPolicy value;
  final ValueChanged<PlaybackPolicy> onChanged;
  final bool enabled;

  /// سطر إضافي بيظهر في حالات معيّنة (مثلاً «الاختيار افتراضي لكل عرض»).
  final String? lockedNote;

  bool get _on => value == PlaybackPolicy.mobileTabletDesktop;

  String get _title {
    switch (scope) {
      case DesktopKeyScope.request:
      case DesktopKeyScope.offer:
        return 'الجلسة متاحة على تطبيق سطح المكتب كمان؟';
      case DesktopKeyScope.course:
        return 'الكورس متاح على تطبيق سطح المكتب كمان؟';
      case DesktopKeyScope.group:
        return 'فيديوهات المجموعة متاحة على تطبيق سطح المكتب كمان؟';
    }
  }

  String get _offText {
    switch (scope) {
      case DesktopKeyScope.request:
        return 'الجلسة وتسجيلاتها بتتفتح من تطبيق الموبايل والتابلت. افتح المفتاح لو عايز الجلسة تتفتح من تطبيق سطح المكتب كمان.';
      case DesktopKeyScope.offer:
        return 'الجلسة هتتفتح من تطبيق الموبايل والتابلت. افتح المفتاح لو عايزها تتفتح من تطبيق سطح المكتب كمان.';
      case DesktopKeyScope.course:
        return 'الطالب بيشاهدوا من تطبيق الموبايل والتابلت بس. افتح المفتاح لو عايزهم يشاهدوا من تطبيق سطح المكتب كمان.';
      case DesktopKeyScope.group:
        return 'دروس المجموعة بتتفتح من تطبيق الموبايل والتابلت بس. افتح المفتاح لو عايز الطالب يشاهدوا من تطبيق سطح المكتب كمان.';
    }
  }

  String get _onText {
    switch (scope) {
      case DesktopKeyScope.request:
        return 'هتتفتح من تطبيق سطح المكتب كمان. ده الافتراضي اللي هيوصل للمفهمين، وكل واحد يقدر يغيّره في عرضه.';
      case DesktopKeyScope.offer:
        return 'الجلسة هتتفتح من تطبيق سطح المكتب كمان. اقفل المفتاح لو عايزها على الموبايل والتابلت بس.';
      case DesktopKeyScope.course:
      case DesktopKeyScope.group:
        return 'الطالب هيشاهدوا من تطبيق سطح المكتب كمان: علامة مائية باسمهم ورقمهم، والنافذة مستثناة من تسجيل الشاشة.';
    }
  }

  String get _fixedLine {
    switch (scope) {
      case DesktopKeyScope.request:
        return 'الموبايل والتابلت مضمونين في الحالتين. اختيارك هنا افتراضي لكل عرض، واللي هيتنفّذ هو العرض اللي تقبله.';
      case DesktopKeyScope.offer:
        return 'اللي هيتنفّذ هو العرض المقبول: السعر والموعد ونوع الجلسة وسطح التشغيل.';
      case DesktopKeyScope.course:
        return 'الموبايل والتابلت مضمونين في الحالتين، والمتصفح مش سطح للتشغيل.';
      case DesktopKeyScope.group:
        return 'تقدر تغيّر الاختيار ده في أي وقت من تبويب «الفيديوهات» جوه المجموعة.';
    }
  }

  bool get _showLeakDetail => scope == DesktopKeyScope.request;

  @override
  Widget build(BuildContext context) {
    final warningColor = _on ? const Color(0xFFB45309) : const Color(0xFFD97706);
    final warningBg = _on ? const Color(0xFFFFE7C2) : const Color(0xFFFFF6E5);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _on ? warningColor.withOpacity(0.45) : AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.desktop_windows_outlined, size: 18, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              Expanded(child: Text(_title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5))),
              Switch(
                value: _on,
                onChanged: enabled ? (v) => onChanged(v ? PlaybackPolicy.mobileTabletDesktop : PlaybackPolicy.mobileTablet) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: warningBg, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 16, color: warningColor),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'تطبيق سطح المكتب يوفر أمانًا أقل ضد التسريب',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFF7C2D12)),
                      ),
                    ),
                  ],
                ),
                if (_showLeakDetail)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'يعني الجلسة وتسجيلاتها ممكن تتسرب من اللابتوب أكتر من الموبايل.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF92400E), height: 1.5),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(_on ? _onText : _offText, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.6)),
          const SizedBox(height: 8),
          Text(_fixedLine, style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6)),
          if (lockedNote != null) ...[
            const SizedBox(height: 4),
            Text(lockedNote!, style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.6)),
          ],
        ],
      ),
    );
  }
}
