// شاشات سطح المكتب للأقسام: مجموعات، استفهامات، مفهمين، أعمال، عروضي، طلبات، تنزيلات.
// كلها من دوال السيرفر بـBearer token.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/desktop_api_service.dart';
import '../../services/download_service.dart';
import '../../services/auth_state.dart';
import '../../theme/app_theme.dart';
import 'desktop_tabs.dart';

List<DesktopItem> _items(dynamic raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map(DesktopItem.fromMap).toList();
}

class DesktopGroupsScreen extends StatelessWidget {
  const DesktopGroupsScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-groups',
        title: 'المجموعات',
        emptyText: 'مفيش مجموعات لسه.',
        onTapItem: (item) => context.push('/desktop-group/${item.id}'),
        load: () async => _items((await DesktopApiService().feed(section: 'groups'))['groups']),
      );
}

class DesktopIstifhamsScreen extends StatelessWidget {
  const DesktopIstifhamsScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-istifhams',
        title: 'استفهاماتي',
        emptyText: 'مفيش استفهامات طلبتها لسه.',
        onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
        load: () async => _items((await DesktopApiService().feed(section: 'istifhams'))['istifhams']),
      );
}

class DesktopMufhemsScreen extends StatelessWidget {
  const DesktopMufhemsScreen({super.key});
  @override
  Widget build(BuildContext context) => const DesktopMufhemsTab();
}

class DesktopPortfolioScreen extends StatelessWidget {
  const DesktopPortfolioScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-portfolio',
        title: 'أعمال المفهمين',
        emptyText: 'مفيش أعمال معتمدة لسه.',
        load: () async => _items((await DesktopApiService().feed(section: 'portfolio'))['portfolio']),
      );
}

class DesktopMyWorksScreen extends StatelessWidget {
  const DesktopMyWorksScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-my-works',
        title: 'أعمالي',
        emptyText: 'مفيش أعمال ضفتها لسه.',
        load: () async => _items((await DesktopApiService().feed(section: 'myWorks'))['myWorks']),
      );
}

class DesktopOffersScreen extends StatelessWidget {
  const DesktopOffersScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-offers',
        title: 'عروضي',
        emptyText: 'مفيش عروض قدمتها لسه.',
        load: () async => _items((await DesktopApiService().feed(section: 'myOffers'))['myOffers']),
      );
}

class DesktopBrowseRequestsScreen extends StatelessWidget {
  const DesktopBrowseRequestsScreen({super.key});
  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-browse-requests',
        title: 'طلبات الاستفهام',
        emptyText: 'مفيش طلبات مفتوحة دلوقتي.',
        onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
        load: () async => _items((await DesktopApiService().feed(section: 'openRequests'))['openRequests']),
      );
}

/// التنزيلات على سطح المكتب: بتقرا من نفس خدمة التنزيل المحلية بمعرّف الجلسة.
class DesktopDownloadsScreen extends StatefulWidget {
  const DesktopDownloadsScreen({super.key});
  @override
  State<DesktopDownloadsScreen> createState() => _DesktopDownloadsScreenState();
}

class _DesktopDownloadsScreenState extends State<DesktopDownloadsScreen> {
  late Future<List<DownloadItem>> _f;

  @override
  void initState() {
    super.initState();
    _f = DownloadService.instance.list(AuthState.uid.value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('التحميلات'),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () => setState(() => _f = DownloadService.instance.list(AuthState.uid.value)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<DownloadItem>>(
        future: _f,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final list = s.data ?? const <DownloadItem>[];
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('مفيش ملفات محمّلة على الجهاز. التحميل متاح من شاشة الكورس على الموبايل.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: list
                .map((d) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.download_done, color: AppColors.primaryDark),
                        title: Text(d.title),
                        subtitle: Text('${(d.sizeBytes / 1048576).toStringAsFixed(1)} م.ب'),
                      ),
                    ))
                .toList(),
          );
        },
      ),
    );
  }
}
