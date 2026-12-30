import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// قسم 6 / AND-15 / AND-27: سياسة التشغيل محفوظة في `playback_policy` جوه
/// `courses/{id}` و`istifhams/{id}`. السيرفر هو اللي بيكتبها، والتطبيق **بيقراها
/// ويعرضها بس** — مفيش أي كتابة من العميل.
class PlaybackPolicyNotice extends StatelessWidget {
  final Object? policy;
  const PlaybackPolicyNotice({super.key, this.policy});

  static const _labels = {'mobile': 'الموبايل والتابلت', 'desktop': 'سطح المكتب', 'web': 'المتصفح'};

  Set<String> _allowed() {
    final p = policy;
    if (p is Map) {
      final out = <String>{};
      p.forEach((k, v) {
        if (v == true) out.add(k.toString());
      });
      return out;
    }
    if (p is List) return p.map((e) => e.toString()).toSet();
    if (p is String && p.trim().isNotEmpty) {
      return p.split(RegExp(r'[,\s]+')).where((e) => e.isNotEmpty).toSet();
    }
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final allowed = _allowed();
    if (allowed.isEmpty) return const SizedBox.shrink();
    final all = allowed.length >= 3;
    final names = allowed.map((k) => _labels[k] ?? k).toList();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: AppColors.accentLight, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.devices_outlined, color: AppColors.accent, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              all ? 'التشغيل متاح على كل المنصات' : 'التشغيل متاح على: ${names.join(' • ')}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            if (all)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Text('فتح التشغيل على أربع منصات بيزود احتمال التسريب.',
                    style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              ),
          ]),
        ),
      ]),
    );
  }
}
