import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/admin_view_mode.dart';
import '../services/auth_state.dart';
import '../theme/app_theme.dart';
import 'hub_common.dart';

/// القائمة الجانبية: نفس أقسام المنصة، وكل صفحة تُفتح داخل التطبيق.
class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid;

    void go(String route) {
      Navigator.pop(context); // إغلاق القائمة
      context.push(route);
    }

    Widget item(IconData icon, String label, String route) => ListTile(
          dense: true,
          leading: Icon(icon, color: AppColors.primaryDark),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          onTap: () => go(route),
        );

    Widget web(IconData icon, String label, String path, {String? subtitle}) => ListTile(
          dense: true,
          leading: Icon(icon, color: AppColors.muted),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
          onTap: () {
            Navigator.pop(context);
            openWebPage(context, path);
          },
        );

    Widget heading(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
          child: Text(t, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w800, fontSize: 12)),
        );

    return Drawer(
      child: SafeArea(
        child: StreamBuilder<String>(
          stream: uid == null ? const Stream.empty() : watchWebRole(uid),
          builder: (context, roleSnap) {
            final isMufhem = roleSnap.data == 'mufhem';
            return ListView(padding: EdgeInsets.zero, children: [
              Container(
                padding: const EdgeInsets.all(18),
                color: AppColors.primaryLight,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('فهمت', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppColors.primaryDark)),
                  const SizedBox(height: 4),
                  if (Platform.isWindows)
                    ValueListenableBuilder<String>(
                      valueListenable: AuthState.displayName,
                      builder: (context, name, _) => Text(
                        name.isNotEmpty ? name : AuthState.email.value,
                        style: const TextStyle(color: AppColors.ink),
                      ),
                    )
                  else
                    Text(user?.displayName?.isNotEmpty == true ? user!.displayName! : (user?.email ?? ''), style: const TextStyle(color: AppColors.ink)),
                  const SizedBox(height: 10),
                  // في وضع رؤية الإدارة مفيش تبديل حقيقي للوضع: الرؤية نفسها بتحدد الدور المعروض.
                  if (uid != null && !AdminViewModeService.instance.isActive)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await setWebRole(uid, isMufhem ? 'mustafhem' : 'mufhem');
                          messenger.showSnackBar(
                            SnackBar(content: Text(isMufhem ? 'بقيت في وضع المستفهم' : 'بقيت في وضع المُفهم')),
                          );
                        } catch (e) {
                          // بنعرض سبب الرفض الحقيقي بدل رسالة عامة (كانت بتخفي الباج).
                          messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
                        }
                      },
                      icon: const Icon(Icons.swap_horiz),
                      label: Text(isMufhem ? 'أنت في وضع المُفهم • تحويل لمُستفهم' : 'أنت في وضع المُستفهم • تحويل لمُفهم'),
                    ),
                ]),
              ),
              // أعلى «المزيد»: حسابي ثم المحفظة مباشرة تحته
              item(Icons.person_outline, 'حسابي', '/account'),
              // لوحة تحكم الإدارة: على ويندوز شاشة داخل التطبيق (دوال onCall).
              if (Platform.isWindows)
                item(Icons.admin_panel_settings_outlined, 'لوحة التحكم', '/desktop-admin'),
              // توثيق الحساب: شاشة ويندوز (OTP واتساب + رفع المستندات).
              if (Platform.isWindows)
                item(Icons.verified_user_outlined, 'توثيق الحساب', '/desktop-identity'),
              // SHR-41: مفيش «محفظة» ولا «شحن رصيد» على الموبايل — الدفع بوسيلة دفع مباشرة.
              // AND-19: مكانهم مدفوعاتي (تبويبين) وعمليات السحب، بنفس ترتيب الويب.
              if (Platform.isWindows)
                item(Icons.account_balance_wallet_outlined, 'المحفظة', '/desktop-wallet')
              else ...[
                item(Icons.account_balance_wallet_outlined, 'المحفظة', '/wallet'),
                item(Icons.add_card_outlined, 'شحن الرصيد', '/wallet/topup'),
                item(Icons.receipt_long_outlined, 'مدفوعاتي', '/account/payments'),
                item(Icons.account_balance_outlined, 'عمليات السحب', '/account/withdrawals'),
                item(Icons.report_gmailerrorred_outlined, 'شكاويّا', '/account/complaints'),
              ],
              item(Icons.groups_outlined, 'المجموعات', '/groups'),
              item(Icons.favorite_border, 'المفضلة', '/favorites'),
              item(Icons.download_for_offline_outlined, 'التحميلات', '/downloads'),
              item(Icons.workspace_premium_outlined, 'شهاداتي', '/certificates'),
              item(Icons.notifications_none, 'الإشعارات', '/notifications'),
              // طلب محمد: عروضي وأعمالي تظهر دايمًا في «المزيد» بنفس وظيفتها على
              // الويب (مش مربوطة بوضع الحساب). W-64: «استفهاماتي» اتشالت — القسم
              // الرئيسي «الاستفهامات» بقى مقسوم لـ«طرحتها» و«جميع الاستفهامات».
              item(Icons.video_library_outlined, 'أعمالي', '/portfolio/mine'),
              item(Icons.bolt, 'عروضي', '/offers/mine'),
              heading('المساعدة والمعلومات'),
              web(Icons.menu_book_outlined, 'الدليل الإرشادي', '/guide'),
              item(Icons.support_agent, 'خدمة العملاء', '/support-chat'),
              web(Icons.help_outline, 'الأسئلة الشائعة', '/support'),
              web(Icons.support_agent, 'الدعم الفني', '/contact-us'),
              web(Icons.info_outline, 'عن فهمت', '/about'),
              web(Icons.verified_user_outlined, 'ضمان الحقوق', '/guarantees'),
              web(Icons.gavel, 'شروط الاستخدام', '/terms'),
              web(Icons.privacy_tip_outlined, 'سياسة الخصوصية', '/privacy'),
              web(Icons.currency_exchange, 'سياسة الاسترجاع', '/refund-policy'),
              web(Icons.work_outline, 'الوظائف', '/jobs'),
              const SizedBox(height: 20),
            ]);
          },
        ),
      ),
    );
  }
}
