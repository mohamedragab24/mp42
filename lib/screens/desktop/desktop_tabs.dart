// تابات سطح المكتب (ويندوز): كل البيانات بتيجي من دوال السيرفر بـBearer token
// (desktopFeed / desktopBootstrap / getPublicProfiles)، لأن firebase_auth
// وcloud_firestore مالهاش تنفيذ على ويندوز. نفس الشكل اللي الموبايل بيعرضه:
// قائمة بعنوان وصورة وسطر توضيحي، مع حالات تحميل/خطأ/فاضي وإعادة محاولة.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'desktop_more_screens.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/auth_state.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/r2_worker_service.dart';
import '../../services/taxonomy_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/taxonomy_filter_bar.dart';

/// هل الكورس ده بتاع صاحب الحساب؟ لو الرد مفيهوش حقل الملكية بنسيب السيرفر
/// يحكم (القايمة جاية من getMyTeachingCourses أصلًا).
bool _isMine(Map m, String uid) {
  final owner = ['ownerUid', 'ownerId', 'mufhemId', 'teacherId', 'instructorId', 'createdBy']
      .map((k) => (m[k] ?? '').toString().trim())
      .firstWhere((v) => v.isNotEmpty, orElse: () => '');
  if (owner.isEmpty || uid.isEmpty) return true;
  return owner == uid;
}

/// عنصر واحد في أي قائمة على سطح المكتب.
class DesktopItem {
  const DesktopItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.imageUrl = '',
    this.meta = '',
    this.raw = const {},
  });

  final String id;
  final String title;
  final String subtitle;
  final String imageUrl;
  final String meta;

  /// المستند الخام زي ما رجع من السيرفر (للإشعارات: link/type/refId).
  final Map<String, dynamic> raw;

  static DesktopItem fromMap(Map m) => DesktopItem(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? '').toString().trim(),
        subtitle: (m['subtitle'] ?? '').toString().trim(),
        imageUrl: (m['imageUrl'] ?? '').toString().trim(),
        meta: (m['meta'] ?? '').toString().trim(),
        raw: Map<String, dynamic>.from(m),
      );
}

List<DesktopItem> _itemsOf(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map(DesktopItem.fromMap)
      .where((e) => e.id.isNotEmpty || e.title.isNotEmpty)
      .toList();
}

/// قائمة موحّدة: بتحمّل مرة عند الفتح، وفيها سحب للتحديث وزر إعادة محاولة.
class DesktopList extends StatefulWidget {
  const DesktopList({
    super.key,
    required this.title,
    required this.load,
    required this.emptyText,
    this.header,
    this.keyPrefix = 'desktop',
    this.onTapItem,
    this.extraActions = const [],
    this.embedded = false,
    this.trailing,
  });

  final String title;
  final Future<List<DesktopItem>> Function() load;
  final String emptyText;
  final Widget? header;
  final String keyPrefix;
  final void Function(DesktopItem item)? onTapItem;

  /// أزرار إضافية في شريط العنوان (زي «تحديد الكل كمقروء» في الإشعارات).
  final List<Widget> extraActions;

  /// داخل تبويب في هيكل سطح المكتب: التبويب عنده AppBar أصلاً، فمن غير
  /// شريط تاني (كان بيطلع شريطين فوق بعض في نفس الشاشة).
  final bool embedded;

  /// زر/إجراء لكل عنصر (زي «إلغاء الاستفهام» في «عروضي» — ج-٩).
  final Widget? Function(DesktopItem item)? trailing;

  @override
  State<DesktopList> createState() => _DesktopListState();
}

class _DesktopListState extends State<DesktopList> {
  List<DesktopItem> _items = const [];
  bool _loading = true;
  String? _error;

  // W-54: تحديث تلقائي صامت كل ٣٠ ثانية (من غير spinner) عشان القايمة ماترمشش.
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _run();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _run(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _run({bool silent = false}) async {
    if (silent) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final items = await widget.load();
      if (!mounted) return;
      if (silent && _sameItems(items, _items)) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر تحميل البيانات: $e';
        _loading = false;
      });
    }
  }

  bool _sameItems(List<DesktopItem> a, List<DesktopItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: ValueKey('${widget.keyPrefix}-scaffold'),
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(widget.title),
              centerTitle: true,
              actions: [
                ...widget.extraActions,
                ...desktopAppBarActions(context),
                IconButton(
                  key: ValueKey('${widget.keyPrefix}-refresh'),
                  tooltip: 'تحديث',
                  onPressed: _loading ? null : _run,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: _run,
        child: Builder(
          builder: (context) {
            if (_loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error != null) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 12),
                  Center(
                    child: OutlinedButton(onPressed: _run, child: const Text('حاول تاني')),
                  ),
                ],
              );
            }
            return DesktopPage(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (widget.embedded)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge)),
                        IconButton(
                          key: ValueKey('${widget.keyPrefix}-refresh'),
                          tooltip: 'تحديث',
                          onPressed: _loading ? null : _run,
                          icon: const Icon(Icons.refresh),
                        ),
                      ]),
                    ),
                  if (widget.header != null) widget.header!,
                  if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(widget.emptyText, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
                    )
                  else
                    DesktopGrid(
                      items: _items
                          .map((it) => _ItemCard(
                                item: it,
                                keyPrefix: widget.keyPrefix,
                                onTap: widget.onTapItem == null ? null : () => widget.onTapItem!(it),
                                trailing: widget.trailing?.call(it),
                              ))
                          .toList(),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// أغلفة الكورسات بتيجي من السيرفر كـtoken (r2cover:...) مش رابط جاهز،
/// فبنحوّلها لرابط العامل، وأي حاجة تانية بنستخدمها زي ما هي.
Widget _image(String raw) {
  final url = R2WorkerService.tokenToUrl(raw) ?? raw;
  if (url.trim().isEmpty) {
    return Container(
      color: AppColors.emeraldLight,
      child: const Icon(Icons.school_outlined, color: AppColors.primaryDark),
    );
  }
  return Image.network(
    url,
    fit: BoxFit.cover,
    errorBuilder: (_, __, ___) => Container(
      color: AppColors.emeraldLight,
      child: const Icon(Icons.school_outlined, color: AppColors.primaryDark),
    ),
  );
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.keyPrefix, this.onTap, this.trailing});

  final DesktopItem item;
  final String keyPrefix;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: ValueKey('$keyPrefix-item-${item.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 64,
                height: 64,
                child: _image(item.imageUrl),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title.isEmpty ? 'بدون عنوان' : item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                  ),
                  if (item.subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ),
                  if (item.meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        item.meta,
                        style: const TextStyle(color: AppColors.primaryDark, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
        ),
      ),
    );
  }
}

/// «الكورسات»: كورساتي (من bootstrap) + كل الكورسات المنشورة.
class DesktopCoursesTab extends StatefulWidget {
  const DesktopCoursesTab({super.key});

  @override
  State<DesktopCoursesTab> createState() => _DesktopCoursesTabState();
}

class _DesktopCoursesTabState extends State<DesktopCoursesTab> {
  final _api = DesktopApiService();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الكورسات'),
          centerTitle: true,
          actions: [
            // W-60: إضافة كورس جديد بيفتح مسار الرفع الكامل (فيديوهات + ملفات +
            // اختبارات) اللي بيستخدم createCourse / createCourseFileUploadUrl /
            // createCourseQuiz زي الموبايل والويب.
            IconButton(
              key: const ValueKey('desktop-new-course'),
              tooltip: 'إضافة كورس جديد',
              onPressed: () => context.push('/desktop-course-new'),
              icon: const Icon(Icons.add_circle_outline),
            ),
            IconButton(
              key: const ValueKey('desktop-teaching-courses'),
              tooltip: 'كورساتي كمُفهم (مسودات/مراجعة/منشورة)',
              onPressed: () => context.push('/desktop-teaching-courses'),
              icon: const Icon(Icons.school_outlined),
            ),
            ...desktopAppBarActions(context),
          ],
          bottom: const TabBar(tabs: [
            Tab(text: 'كورسات أنشأتها'),
            Tab(text: 'كورسات اشتريتها'),
            Tab(text: 'جميع الكورسات'),
          ]),
        ),
        body: TabBarView(
          children: [
            // كورسات أنشأتها كمُفهم (نفس مصدر شاشة «كورساتي كمُفهم»).
            DesktopList(
              keyPrefix: 'desktop-created-courses',
              embedded: true,
              title: 'كورسات أنشأتها',
              emptyText: 'معملتش كورس لسه. تقدر ترفع كورس من زر «+» في «كورساتي كمُفهم».',
              onTapItem: (item) => context.push('/desktop-course/${item.id}'),
              load: () async {
                final r = await _api.call('getMyTeachingCourses', const {});
                final raw = r['courses'] ?? r['items'] ?? const [];
                final me = AuthState.uid.value;
                return (raw is List ? raw : const [])
                    .whereType<Map>()
                    .map((m) => m.cast<String, dynamic>())
                    .where((m) => (m['id'] ?? '').toString().isNotEmpty)
                    // ملكية الكورس: لو الرد فيه صاحب الكورس، منعرضش غير كورساتي.
                    // التصفية الحقيقية على السيرفر، ودي حزام تاني في الواجهة.
                    .where((m) => _isMine(m, me))
                    .map((m) => DesktopItem(
                          id: (m['id'] ?? '').toString(),
                          title: (m['title'] ?? 'بدون عنوان').toString(),
                          subtitle: arabicStatus((m['reviewStatus'] ?? m['status'] ?? '').toString()),
                          imageUrl: (m['coverUrl'] ?? '').toString(),
                          raw: m,
                        ))
                    .toList();
              },
            ),
            DesktopList(
              keyPrefix: 'desktop-my-courses',
              embedded: true,
              title: 'كورسات اشتريتها',
              emptyText: 'مشترتش كورس لسه. الكورسات المتاحة في تبويب «جميع الكورسات».',
              onTapItem: (item) => context.push('/desktop-course/${item.id}'),
              load: () async {
                final data = await _api.bootstrap(await _api.token());
                final all = _itemsOf(data['courses']);
                // باج الإنتاج: التبويب كان بيعرض كل الكورسات. بنعرض المشتراة بس،
                // والقايمة نفسها جاية من دالة السيرفر اللي بترجّع المشترى فعلاً.
                Set<String> purchased = <String>{};
                var known = false;
                try {
                  purchased = await DesktopActionsService.instance.purchasedCourseIds();
                  known = true;
                } catch (_) {}
                if (!known) return all;
                return all.where((i) => purchased.contains(i.id)).toList();
              },
            ),
            DesktopCategoryList(
              keyPrefix: 'desktop-all-courses',
              embedded: true,
              title: 'جميع الكورسات',
              section: 'courses',
              itemsKey: 'courses',
              emptyText: 'مفيش كورسات منشورة دلوقتي.',
              onTapItem: (item) => context.push('/desktop-course/${item.id}'),
            ),
          ],
        ),
      ),
    );
  }
}

/// «المجموعات»: مجموعاتي اللي أنشأتها + اللي انضميت لها.
class DesktopGroupsTab extends StatelessWidget {
  const DesktopGroupsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DesktopCategoryList(
      keyPrefix: 'desktop-groups',
      title: 'المجموعات',
      section: 'groups',
      itemsKey: 'groups',
      emptyText: 'مفيش مجموعات لسه. لما تنضم لمجموعة أو تنشئ واحدة هتظهر هنا.',
      onTapItem: (item) => context.push('/desktop-group/${item.id}'),
    );
  }
}

/// «الاستفهامات»: طلباتي اللي طلبتها من المفهمين.
/// W-61: زر «طرح استفهام جديد» في وضع المستفهم بس — بنقرا دور الحساب من
/// `desktopRole`، ولو الدور مش معروف بنسيبه ظاهر (أمان للنسخ اللي مايترجعش دور).
class DesktopIstifhamsTab extends StatefulWidget {
  const DesktopIstifhamsTab({super.key});

  @override
  State<DesktopIstifhamsTab> createState() => _DesktopIstifhamsTabState();
}

class _DesktopIstifhamsTabState extends State<DesktopIstifhamsTab> {
  String _role = '';

  @override
  void initState() {
    super.initState();
    _loadRole();
  }

  Future<void> _loadRole() async {
    try {
      final r = await DesktopApiService().myRole();
      final v = (r['role'] ?? r['mode'] ?? r['accountType'] ?? '').toString().trim().toLowerCase();
      if (mounted && v.isNotEmpty) setState(() => _role = v);
    } catch (_) {
      // فشل قراءة الدور ميمنعش الاستخدام — الزرار بيفضل ظاهر.
    }
  }

  @override
  Widget build(BuildContext context) {
    final showNew = _role != 'mufhem';
    return DesktopCategoryList(
      keyPrefix: 'desktop-istifhams',
      title: 'الاستفهامات',
      section: 'istifhams',
      itemsKey: 'istifhams',
      emptyText: 'مفيش استفهامات طلبتها لسه.',
      // W-57: الاستفهامات بقت فيها categorySub، فالفلتر شغال عليها. الأعداد
      // مش داخلة في counts (الأساس كورسات+أعمال+مجموعات) فبنخفيها هنا.
      showTaxonomyCounts: false,
      onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
      extraActions: [
        if (showNew)
          IconButton(
            key: const ValueKey('desktop-new-istifham'),
            tooltip: 'طرح استفهام جديد',
            onPressed: () => context.push('/desktop-istifham-new'),
            icon: const Icon(Icons.add_circle_outline),
          ),
      ],
    );
  }
}

/// «المفهمين»: نفس دالة getPublicProfiles اللي بيستخدمها الموبايل.
class DesktopMufhemsTab extends StatelessWidget {
  const DesktopMufhemsTab({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      // W-33: مدخل معرض «أعمال المفهمين» من تاب المفهمين.
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () => context.push('/desktop-works'),
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: const Text('أعمال المفهمين'),
          ),
        ),
      ),
      // W-36: المُفهّم يرفع/يعدّل/يحذف أعماله من ويندوز.
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('desktop-my-works-entry'),
            onPressed: () => context.push('/desktop-my-works-upload'),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('أعمالي (رفع وتعديل)'),
          ),
        ),
      ),
      Expanded(child: _list(context)),
    ]);
  }

  Widget _list(BuildContext context) {
    return DesktopList(
      keyPrefix: 'desktop-mufhems',
      embedded: embedded,
      title: 'المفهمين',
      emptyText: 'مفيش مفهمين معروضين دلوقتي.',
      onTapItem: (item) => context.push('/desktop-mufhem/${item.id}'),
      load: () async {
        final data = await DesktopApiService().publicProfiles();
        final raw = data['profiles'];
        if (raw is! List) return const <DesktopItem>[];
        return raw.whereType<Map>().map((m) {
          final rating = m['rating'];
          final count = m['ratingCount'];
          final meta = [
            if ((m['specialization'] ?? '').toString().trim().isNotEmpty) m['specialization'].toString(),
            if (rating is num && rating > 0) '⭐ ${rating.toStringAsFixed(1)}${count is num && count > 0 ? " ($count)" : ""}',
          ].join(' · ');
          return DesktopItem(
            id: (m['id'] ?? '').toString(),
            title: (m['fullName'] ?? '').toString().trim(),
            subtitle: (m['bio'] ?? '').toString().trim(),
            imageUrl: (m['profilePictureUrl'] ?? '').toString().trim(),
            meta: meta,
          );
        }).toList();
      },
    );
  }
}

/// قائمة بقسم واحد + فلتر تصنيف (زي الموبايل): بتقرا التصنيفات من السيرفر
/// وتفلتر عليه بدل ما تجيب كل حاجة وتفلتر في الواجهة.
class DesktopCategoryList extends StatefulWidget {
  const DesktopCategoryList({
    super.key,
    required this.keyPrefix,
    required this.title,
    required this.section,
    required this.itemsKey,
    required this.emptyText,
    this.onTapItem,
    this.extraActions = const [],
    this.embedded = false,
    this.taxonomyFilter = true,
    this.showTaxonomyCounts = true,
  });

  final String keyPrefix;
  final String title;
  final String section;
  final String itemsKey;
  final String emptyText;
  final void Function(DesktopItem item)? onTapItem;

  /// أزرار إضافية في شريط العنوان (زي «طلب استفهام جديد»).
  final List<Widget> extraActions;

  /// نفس فكرة DesktopList.embedded: التبويب عنده AppBar، فمفيش شريط تاني.
  final bool embedded;

  /// W-57: فلتر التصنيفات الموحد. بيتقفل للاستفهامات لحد ما `categorySub`
  /// يوصل في عناصرها، عشان ما نفلترش عناصر مش عليها التصنيف.
  final bool taxonomyFilter;

  /// الأعداد بتيجي من courses+works+groups، فشاشة عناصرها مش داخلة في العدّ
  /// (الاستفهامات) بتقفلها بدل ما تعرض أرقام مش دقيقة.
  final bool showTaxonomyCounts;

  @override
  State<DesktopCategoryList> createState() => _DesktopCategoryListState();
}

class _DesktopCategoryListState extends State<DesktopCategoryList> {
  final _api = DesktopApiService();
  Taxonomy _taxonomy = Taxonomy.empty;
  Map<String, int> _counts = const {};
  String _selected = '';
  List<DesktopItem> _items = const [];
  bool _loading = true;
  String? _error;

  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _loadItems();
    // W-54: نفس التحديث الصامت كل ٣٠ ثانية.
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _loadItems(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    if (!widget.taxonomyFilter) return;
    try {
      final b = await _api.taxonomyBundle();
      if (!mounted) return;
      setState(() {
        _taxonomy = b.taxonomy;
        _counts = b.counts;
      });
    } catch (_) {}
  }

  Future<void> _loadItems({bool silent = false}) async {
    if (silent) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
    }
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await _api.feed(section: widget.section, categorySub: _selected);
      if (!mounted) return;
      final fresh = _itemsOf(data[widget.itemsKey]);
      if (silent && fresh.length == _items.length) {
        var same = true;
        for (var i = 0; i < fresh.length; i++) {
          if (fresh[i].id != _items[i].id) {
            same = false;
            break;
          }
        }
        if (same) return;
      }
      setState(() {
        _items = fresh;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() {
        _error = e is DesktopApiException ? e.message : 'تعذّر التحميل: $e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: ValueKey('${widget.keyPrefix}-scaffold'),
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(widget.title),
              centerTitle: true,
              actions: [
                ...desktopAppBarActions(context),
                IconButton(onPressed: _loading ? null : _loadItems, icon: const Icon(Icons.refresh)),
              ],
            ),
      body: DesktopPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.embedded)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge)),
                  IconButton(
                    key: ValueKey('${widget.keyPrefix}-refresh'),
                    tooltip: 'تحديث',
                    onPressed: _loading ? null : _loadItems,
                    icon: const Icon(Icons.refresh),
                  ),
                ]),
              ),
            if (widget.taxonomyFilter && !_taxonomy.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TaxonomyFilterBar(
                  taxonomy: _taxonomy,
                  selected: _selected,
                  counts: _counts,
                  showCounts: widget.showTaxonomyCounts,
                  onChanged: (v) {
                    setState(() => _selected = v);
                    _loadItems();
                  },
                ),
              ),
            Expanded(
              child: Builder(
                builder: (context) {
                  if (_loading) return const Center(child: CircularProgressIndicator());
                  if (_error != null) {
                    return Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                        const SizedBox(height: 10),
                        OutlinedButton(onPressed: _loadItems, child: const Text('حاول تاني')),
                      ]),
                    );
                  }
                  if (_items.isEmpty) {
                    return Center(child: Text(widget.emptyText, style: const TextStyle(color: AppColors.muted)));
                  }
                  return SingleChildScrollView(
                    child: DesktopGrid(
                      items: _items
                          .map((it) => _ItemCard(
                                item: it,
                                keyPrefix: widget.keyPrefix,
                                onTap: widget.onTapItem == null ? null : () => widget.onTapItem!(it),
                              ))
                          .toList(),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
