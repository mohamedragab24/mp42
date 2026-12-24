// مقاسات سطح المكتب: خطوط أكبر، شبكات متعددة الأعمدة، وعرض أقصى للمحتوى.
// كل حاجة بتتحسب من عرض الشاشة (مش قيمة ثابتة)، عشان 1366 و1920 و2560 كلهم يبقوا مقروئين.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';

class DesktopMetrics {
  DesktopMetrics._();

  static bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// مقياس الخط: موبايل = 1.0، لابتوب صغير 1.12، شاشة 1080p = 1.25، شاشات عريضة 1.4.
  static double textScale(double width) {
    if (width >= 2400) return 1.6;
    if (width >= 1700) return 1.45;
    if (width >= 1200) return 1.34;
    if (width >= 900) return 1.26;
    return 1.12;
  }

  /// أقصى عرض للمحتوى: النص مايمتدش على 1400 بكسل.
  static double maxContentWidth(double width) => width >= 2000 ? 1400 : (width >= 1400 ? 1200 : width);

  /// عدد الأعمدة في الشبكات.
  static int columns(double width) {
    if (width >= 2200) return 4;
    if (width >= 1600) return 3;
    if (width >= 1000) return 2;
    return 1;
  }

  /// حشو الصفحة على سطح المكتب.
  static EdgeInsets pagePadding(double width) {
    final h = width >= 1600 ? 40.0 : (width >= 1200 ? 32.0 : 20.0);
    return EdgeInsets.symmetric(horizontal: h, vertical: 20);
  }

  static double gap(double width) => width >= 1600 ? 20 : 14;
}

/// يلفّ محتوى أي شاشة: توسيط + أقصى عرض + حشو ديسكتوب.
class DesktopPage extends StatelessWidget {
  const DesktopPage({super.key, required this.child, this.maxWidth});
  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth ?? DesktopMetrics.maxContentWidth(w)),
        child: Padding(padding: DesktopMetrics.pagePadding(w), child: child),
      ),
    );
  }
}

/// بيطبّق مقياس الخط على كل التطبيق على سطح المكتب (بدون لمس الشاشات واحدة واحدة).
class DesktopTextScale extends StatelessWidget {
  const DesktopTextScale({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!DesktopMetrics.isDesktop) return child;
    final mq = MediaQuery.of(context);
    final scale = DesktopMetrics.textScale(mq.size.width);
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(scale)),
      child: child,
    );
  }
}

/// شبكة متجاوبة: بتتحول لأعمدة على الشاشات الكبيرة بدل عمود واحد عريض.
class DesktopGrid extends StatelessWidget {
  const DesktopGrid({super.key, required this.items, this.minItemWidth = 320});
  final List<Widget> items;
  final double minItemWidth;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) {
        final width = MediaQuery.sizeOf(context).width;
        var cols = DesktopMetrics.columns(width);
        // لو العنصر أضيق من الحد الأدنى نقلّل عمود.
        while (cols > 1 && (c.maxWidth / cols) < minItemWidth) {
          cols--;
        }
        final gap = DesktopMetrics.gap(width);
        var itemWidth = (c.maxWidth - gap * (cols - 1)) / cols;
        // سقف لعرض الكارت: كارت واحد مايمدّدش نفسه على نص الشاشة.
        if (itemWidth > 380) itemWidth = 380;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: items.map((e) => SizedBox(width: itemWidth, child: e)).toList(),
        );
      },
    );
  }
}

/// الشريط الجانبي الثابت — بيستخدم في الشاشات اللي بره الهيكل (تفاصيل كورس،
/// تفاصيل مجموعة، إلخ) عشان الشكل يفضل واحد في كل الشاشات.
class DesktopSideRail extends StatelessWidget {
  const DesktopSideRail({super.key, this.selected = -1});

  /// رقم التبويب المحدد (0..3)، أو -1 لو مفيش تحديد.
  final int selected;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final extended = width >= 1500;
    return NavigationRail(
      extended: extended,
      minExtendedWidth: 220,
      minWidth: 92,
      // الاسم تحت الأيقونة في كل الأوضاع (طلب محمد) مع مسافة بين كل قسم والتاني.
      labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
      groupAlignment: -0.9,
      selectedIndex: selected >= 0 ? selected : null,
      onDestinationSelected: (i) => context.go('/home?tab=$i'),
      leading: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: extended
            ? const Text('فهمت', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: AppColors.primaryDark))
            : const Icon(Icons.school, color: AppColors.primaryDark),
      ),
      destinations: const [
        NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: Text('الكورسات')),
        NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: Text('المجموعات')),
        NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.help_outline), selectedIcon: Icon(Icons.help), label: Text('الاستفهامات')),
        NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: Text('المفهمين')),
        NavigationRailDestination(padding: EdgeInsets.symmetric(vertical: 10), icon: Icon(Icons.menu), label: Text('المزيد')),
      ],
    );
  }
}

/// هيكل الشاشات الفرعية (تفاصيل مجموعة/استفهام/مفهم/عمل/تحميلات):
/// نفس الشريط الجانبي الثابت زي الشاشات الرئيسية، عشان الشكل يفضل واحد.
class DesktopDetailScaffold extends StatelessWidget {
  const DesktopDetailScaffold({super.key, required this.appBar, required this.body});

  final PreferredSizeWidget appBar;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: Row(
        children: [
          const DesktopSideRail(),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// حالات السيرفر بالإنجليزي (pending/approved/...) بتتعرض بالعربي زي الموبايل.
String arabicStatus(String raw) {
  const map = {
    'pending': 'قيد المراجعة',
    'approved': 'مقبول',
    'rejected': 'مرفوض',
    'stopped': 'متوقف',
    'published': 'منشور',
    'draft': 'مسودة',
    'active': 'نشط',
    'open': 'مفتوح',
    'closed': 'مغلق',
    'completed': 'مكتمل',
    'cancelled': 'ملغي',
    'canceled': 'ملغي',
    'accepted': 'مقبول',
    'in_progress': 'جاري',
    'scheduled': 'مجدولة',
    'live': 'مباشر',
    'ended': 'منتهية',
    'paid': 'مدفوع',
    'unpaid': 'غير مدفوع',
  };
  final k = raw.trim().toLowerCase();
  if (k.isEmpty) return '—';
  return map[k] ?? raw;
}
