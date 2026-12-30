import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_state.dart';
import '../services/download_service.dart';
import '../services/api_functions.dart';
import '../theme/app_theme.dart';

/// شاشة «التحميلات»: الفيديوهات المحفوظة على الجهاز للتشغيل أوفلاين (بند 7).
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late Future<List<DownloadItem>> _f = _load();

  // على ويندوز مفيش FirebaseAuth، فبناخد المعرّف من جلسة REST.
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? AuthState.uid.value;

  /// D-03: قبل العرض بنمسح المنتهي وغير المشترى (المصدر السيرفر).
  /// لو معرفناش نجيب قايمة المشترى مش بنمسح حاجة — عشان ما نمسحش تحميلات شغالة.
  Future<List<DownloadItem>> _load() async {
    final uid = _uid;
    if (uid.isNotEmpty) {
      Set<String>? entitled;
      try {
        final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
            .httpsCallable('getMyPurchasedCourseIds')
            .call<Map<String, dynamic>>();
        entitled = ((r.data['courseIds'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toSet();
      } catch (_) {
        entitled = null;
      }
      if (entitled != null) {
        await DownloadService.instance.purgeExpired(uid, entitledCourseIds: entitled);
      }
    }
    return DownloadService.instance.list(uid);
  }

  Future<void> _refresh() async {
    setState(() => _f = _load());
    await _f.catchError((_) => <DownloadItem>[]);
  }

  Future<void> _delete(DownloadItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف التنزيل'),
        content: Text('حذف «${item.title}» من الجهاز؟ ستبقى متاحة للمشاهدة أونلاين.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    await DownloadService.instance.delete(_uid, item.key);
    _refresh();
  }

  Widget _list(List<DownloadItem> items, {required bool isPdf}) {
    if (items.isEmpty) {
      return ListView(children: [
        Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              isPdf ? 'مفيش ملفات PDF محفوظة. افتح أي ملف PDF مرة وهيتحفظ هنا للقراءة أوفلاين.' : 'مفيش فيديوهات محفوظة.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        ),
      ]);
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final it = items[i];
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.primaryLight,
              child: Icon(isPdf ? Icons.picture_as_pdf_outlined : (it.kind == 'course' ? Icons.play_lesson : Icons.groups),
                  color: AppColors.primaryDark),
            ),
            title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${isPdf ? 'ملف PDF' : (it.kind == 'course' ? 'كورس' : 'مجموعة')}${it.sizeLabel.isEmpty ? '' : ' • ${it.sizeLabel}'}'),
            trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.redAccent), onPressed: () => _delete(it)),
            onTap: () async {
              if (!isPdf) {
                context.push('/downloads/play?title=${Uri.encodeComponent(it.title)}&path=${Uri.encodeComponent(it.filePath)}');
                return;
              }
              // A-16: فتح الملف المحلي (بدون إنترنت) بقارئ الـPDF الافتراضي.
              final ok = await launchUrl(Uri.file(it.filePath), mode: LaunchMode.externalApplication);
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مفيش تطبيق بيفتح PDF على الجهاز.')));
              }
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التحميلات')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<DownloadItem>>(
          future: _f,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final items = s.data ?? const <DownloadItem>[];
            if (items.isEmpty) {
              return ListView(children: const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'لا توجد تنزيلات بعد.\nنزّل أي فيديو من شاشة الدرس أو فيديوهات المجموعة بزر التنزيل لمشاهدته بدون إنترنت.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ),
                ),
              ]);
            }
            // A-16: تبويب «ملفات» للـPDF المحفوظ، وتاني للفيديو.
            final videos = items.where((e) => !e.key.startsWith('pdf:')).toList();
            final pdfs = items.where((e) => e.key.startsWith('pdf:')).toList();
            return DefaultTabController(
              length: 2,
              child: Column(children: [
                const TabBar(tabs: [Tab(text: 'فيديو'), Tab(text: 'ملفات')]),
                Expanded(
                  child: TabBarView(children: [
                    _list(videos, isPdf: false),
                    _list(pdfs, isPdf: true),
                  ]),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}
