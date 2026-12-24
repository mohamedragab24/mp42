// شاشات سطح المكتب للأقسام: مجموعات، استفهامات، مفهمين، أعمال، عروضي، طلبات، تنزيلات.
// كلها من دوال السيرفر بـBearer token.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_api_service.dart';
import '../../services/download_service.dart';
import '../../services/auth_state.dart';
import '../../theme/app_theme.dart';
import 'desktop_more_screens.dart';
import 'desktop_tabs.dart';

List<DesktopItem> _items(dynamic raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map(DesktopItem.fromMap).toList();
}

/// هل المحتوى ده بتاع صاحب الحساب؟ السيرفر بيرجّع أكتر من اسم للحقل حسب النوع،
/// فبنفحص كل الأسماء المحتملة (مفيش أقسام منفصلة في desktopFeed).
bool _ownedBy(Map m, String uid) {
  if (uid.isEmpty) return false;
  for (final k in const ['ownerUid', 'ownerId', 'createdBy', 'uid', 'mufhemId', 'teacherId', 'studentId', 'userId']) {
    if ((m[k] ?? '').toString() == uid) return true;
  }
  return false;
}

/// uid صاحب الحساب من desktopBootstrap (بأكتر من اسم محتمل).
Future<String> _myUid() async {
  try {
    final api = DesktopApiService();
    final b = await api.bootstrap(await api.token());
    for (final k in const ['uid', 'id', 'localId', 'userId']) {
      final v = (b[k] ?? '').toString();
      if (v.isNotEmpty) return v;
    }
  } catch (_) {}
  return '';
}

/// المجموعات: قسمين — «أنشأتها» و«انضممت لها»، بالفلترة على العميل.
class DesktopGroupsScreen extends StatefulWidget {
  const DesktopGroupsScreen({super.key});
  @override
  State<DesktopGroupsScreen> createState() => _DesktopGroupsScreenState();
}

class _DesktopGroupsScreenState extends State<DesktopGroupsScreen> {
  String _uid = '';

  @override
  void initState() {
    super.initState();
    _myUid().then((v) {
      if (mounted) setState(() => _uid = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المجموعات'),
          centerTitle: true,
          actions: [
            IconButton(
              key: const ValueKey('desktop-open-group-invites'),
              tooltip: 'دعواتي',
              icon: const Icon(Icons.mark_email_unread_outlined),
              onPressed: () => context.push('/desktop-group-invites'),
            ),
            ...desktopAppBarActions(context),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'مجموعات أنشأتها'), Tab(text: 'مجموعات انضممت لها')]),
        ),
        body: TabBarView(children: [
          DesktopList(
            keyPrefix: 'desktop-groups-owned',
            embedded: true,
            title: 'مجموعات أنشأتها',
            emptyText: 'معملتش مجموعة لسه.',
            onTapItem: (item) => context.push('/desktop-group/${item.id}'),
            load: () async {
              final all = await DesktopApiService().feed(section: 'groups');
              return _items(all['groups']).where((i) => _ownedBy(i.raw, _uid)).toList();
            },
          ),
          DesktopList(
            keyPrefix: 'desktop-groups-joined',
            embedded: true,
            title: 'مجموعات انضممت لها',
            emptyText: 'مش عضو في مجموعة لسه. الدعوات بتظهر في «دعواتي».',
            onTapItem: (item) => context.push('/desktop-group/${item.id}'),
            load: () async {
              final all = await DesktopApiService().feed(section: 'groups');
              return _items(all['groups']).where((i) => !_ownedBy(i.raw, _uid)).toList();
            },
          ),
        ]),
      ),
    );
  }
}

/// الاستفهامات: «طرحتها» (اللي هو صاحبها) و«جميع الاستفهامات» (المتاحة للعرض).
class DesktopIstifhamsScreen extends StatefulWidget {
  const DesktopIstifhamsScreen({super.key});
  @override
  State<DesktopIstifhamsScreen> createState() => _DesktopIstifhamsScreenState();
}

class _DesktopIstifhamsScreenState extends State<DesktopIstifhamsScreen> {
  String _uid = '';

  @override
  void initState() {
    super.initState();
    _myUid().then((v) {
      if (mounted) setState(() => _uid = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الاستفهامات'),
          centerTitle: true,
          actions: desktopAppBarActions(context),
          bottom: const TabBar(tabs: [Tab(text: 'استفهامات طرحتها'), Tab(text: 'جميع الاستفهامات')]),
        ),
        body: TabBarView(children: [
          DesktopList(
            keyPrefix: 'desktop-istifhams-mine',
            embedded: true,
            title: 'استفهامات طرحتها',
            emptyText: 'مفيش استفهامات طرحتها لسه.',
            onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
            load: () async {
              final all = await DesktopApiService().feed(section: 'istifhams');
              return _items(all['istifhams']).where((i) => _ownedBy(i.raw, _uid)).toList();
            },
          ),
          DesktopList(
            keyPrefix: 'desktop-istifhams-all',
            embedded: true,
            title: 'جميع الاستفهامات',
            emptyText: 'مفيش استفهامات متاحة دلوقتي.',
            onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
            load: () async => _items((await DesktopApiService().feed(section: 'openRequests'))['openRequests']),
          ),
        ]),
      ),
    );
  }
}

/// المفهمين: قسمين — «المفهمين» و«أعمال المفهمين» (مع فلتر التصنيف على الأعمال).
class DesktopMufhemsScreen extends StatelessWidget {
  const DesktopMufhemsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المفهمين'),
          centerTitle: true,
          actions: desktopAppBarActions(context),
          bottom: const TabBar(tabs: [Tab(text: 'المفهمين'), Tab(text: 'أعمال المفهمين')]),
        ),
        body: const TabBarView(children: [
          DesktopMufhemsTab(embedded: true),
          DesktopPortfolioScreen(embedded: true),
        ]),
      ),
    );
  }
}

class DesktopPortfolioScreen extends StatelessWidget {
  const DesktopPortfolioScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context) => DesktopCategoryList(
        keyPrefix: 'desktop-portfolio',
        title: 'أعمال المفهمين',
        section: 'portfolio',
        itemsKey: 'portfolio',
        emptyText: 'مفيش أعمال معتمدة لسه.',
        embedded: embedded,
        onTapItem: (item) => context.push('/desktop-work/${item.id}'),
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
    return DesktopDetailScaffold(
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

/// بروفايل مفهم: بياناته + أعماله المعتمدة، والضغط على عمل بيفتح تفاصيله.
class DesktopMufhemScreen extends StatefulWidget {
  const DesktopMufhemScreen({super.key, required this.mufhemId});
  final String mufhemId;

  @override
  State<DesktopMufhemScreen> createState() => _DesktopMufhemScreenState();
}

class _DesktopMufhemScreenState extends State<DesktopMufhemScreen> {
  final _api = DesktopApiService();
  Map<String, dynamic> _profile = const {};
  List<Map<String, dynamic>> _works = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.mufhemProfile(widget.mufhemId);
      if (!mounted) return;
      setState(() {
        _profile = (data['profile'] as Map?)?.cast<String, dynamic>() ?? const {};
        _works = (data['works'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل المفهم: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (_profile['fullName'] ?? '').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(name.isEmpty ? 'المفهم' : name),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
          }
          final bio = (_profile['bio'] ?? '').toString();
          final spec = (_profile['specialization'] ?? '').toString();
          final rating = _profile['rating'];
          final count = _profile['ratingCount'];
          return DesktopPage(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Row(children: [
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: AppColors.emeraldLight,
                    backgroundImage: (_profile['profilePictureUrl'] ?? '').toString().isNotEmpty
                        ? NetworkImage(_profile['profilePictureUrl'].toString())
                        : null,
                    child: (_profile['profilePictureUrl'] ?? '').toString().isEmpty
                        ? const Icon(Icons.person, size: 34, color: AppColors.primaryDark)
                        : null,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name.isEmpty ? 'بدون اسم' : name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      if (spec.isNotEmpty) Text(spec, style: const TextStyle(color: AppColors.muted)),
                      if (rating is num && rating > 0)
                        Text('⭐ ${rating.toStringAsFixed(1)}${count is num && count > 0 ? " ($count)" : ""}',
                            style: const TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ]),
                if (bio.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(bio, style: const TextStyle(height: 1.6)),
                  ),
                const SizedBox(height: 20),
                Text('أعماله (${_works.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 10),
                if (_works.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('مفيش أعمال معتمدة للمفهم ده.', style: TextStyle(color: AppColors.muted)),
                  )
                else
                  DesktopGrid(
                    items: _works
                        .map((w) => Card(
                              key: ValueKey('desktop-mufhem-work-${w['id']}'),
                              child: ListTile(
                                leading: const Icon(Icons.work_outline, color: AppColors.primaryDark),
                                title: Text((w['title'] ?? '').toString()),
                                subtitle: Text((w['category'] ?? '').toString()),
                              ),
                            ))
                        .toList(),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// تفاصيل عمل بورتفوليو: العنوان والوصف والمفهم والوسائط.
class DesktopWorkScreen extends StatefulWidget {
  const DesktopWorkScreen({super.key, required this.workId});
  final String workId;

  @override
  State<DesktopWorkScreen> createState() => _DesktopWorkScreenState();
}

class _DesktopWorkScreenState extends State<DesktopWorkScreen> {
  final _api = DesktopApiService();
  Map<String, dynamic> _work = const {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.workDetail(widget.workId);
      if (!mounted) return;
      setState(() {
        _work = (data['work'] as Map?)?.cast<String, dynamic>() ?? const {};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل العمل: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = (_work['title'] ?? '').toString();
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: Text(title.isEmpty ? 'العمل' : title),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
      ),
      body: Builder(
        builder: (context) {
          if (_loading) return const Center(child: CircularProgressIndicator());
          if (_error != null) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
          }
          final desc = (_work['description'] ?? '').toString();
          final mufhem = (_work['mufhemName'] ?? '').toString();
          final mufhemId = (_work['mufhemId'] ?? '').toString();
          final media = (_work['mediaUrl'] ?? '').toString();
          final thumb = (_work['thumbnailUrl'] ?? '').toString();
          final img = thumb.isNotEmpty ? thumb : media;
          return DesktopPage(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (mufhem.isNotEmpty)
                  InkWell(
                    onTap: mufhemId.isEmpty ? null : () => context.push('/desktop-mufhem/$mufhemId'),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('للمفهم: $mufhem', style: const TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w800)),
                    ),
                  ),
                if (img.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(img, height: 320, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                if (desc.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(desc, style: const TextStyle(height: 1.7)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
