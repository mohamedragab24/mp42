// شاشات سطح المكتب للأقسام: مجموعات، استفهامات، مفهمين، أعمال، عروضي، طلبات، تنزيلات.
// كلها من دوال السيرفر بـBearer token.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../desktop/desktop_layout.dart';
import '../../widgets/ask_me_button.dart';
import '../../services/device_lock_service.dart';
import '../../desktop/desktop_video_surface.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/categories_service.dart';
import 'desktop_category_select.dart';
import '../../services/download_service.dart';
import '../../services/auth_state.dart';
import '../../theme/app_theme.dart';
import '../../desktop/istifham_restriction.dart';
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
  // تصنيفات `getCategories` للفلترة بالمعرّفات.
  String _groupId = '';
  String _optionId = '';
  int _reload = 0;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _myUid().then((v) {
      if (mounted) setState(() => _uid = v);
    });
  }

  /// شرائح اشتراك المجموعة من السيرفر (`getGroupPricing`).
  /// الشكل محتمل يكون `{plans:[...]}` أو `{tiers:[...]}` أو `{pricing:{...}}`.
  Future<List<Map<String, dynamic>>> _groupPlans() async {
    try {
      final p = await DesktopApiService().call('getGroupPricing', const {});
      final raw = p['plans'] ?? p['tiers'] ?? p['pricing'];
      if (raw is List) {
        return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      }
    } catch (_) {}
    return const <Map<String, dynamic>>[];
  }

  String _planLabel(Map<String, dynamic> t) {
    final name = (t['name'] ?? t['label'] ?? t['title'] ?? '').toString();
    final students = (t['students'] ?? t['seats'] ?? '').toString();
    final gb = (t['gb'] ?? '').toString();
    final price = t['price'] ?? t['amount'] ?? t['monthlyPrice'];
    final parts = <String>[
      if (name.isNotEmpty) name else if (students.isNotEmpty) '$students طالب' else (t['id'] ?? '').toString(),
      if (gb.isNotEmpty) '$gb جيجا',
      if (price is num) '${price.toStringAsFixed(0)} ج.م / شهر' else if (price != null) '$price ج.م / شهر',
    ];
    return parts.join(' • ');
  }

  /// إنشاء مجموعة جديدة: الاسم + الوصف + التصنيف من `getCategories`، والإنشاء
  /// عبر `DesktopActionsService` (مفيش Firebase على ويندوز).
  ///
  /// الأسبوع الأول مجاني بدون شريحة. لو الأسبوع المجاني اتستخدم قبل كده،
  /// السيرفر بيرفض بـ`failed-precondition` وساعتها بنعرض اختيار الشريحة،
  /// والدفع بعد كده من شاشة الاشتراك (بوابة الدفع).
  Future<void> _createGroup() async {
    final nameC = TextEditingController();
    final descC = TextEditingController();
    var choice = const DesktopCategoryValue();
    var busy = false;
    String? error;
    var plans = const <Map<String, dynamic>>[];
    var planId = '';
    // لازم شريحة؟ بتتفعّل لو السيرفر قال إن الأسبوع المجاني اتستخدم.
    var needPlan = false;
    setState(() => _creating = true);
    try {
      plans = await _groupPlans();
    } catch (_) {}
    if (!mounted) return;
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          key: const ValueKey('desktop-create-group-dialog'),
          title: const Text('إنشاء مجموعة جديدة'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  key: const ValueKey('desktop-group-name'),
                  controller: nameC,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'اسم المجموعة *', border: OutlineInputBorder()),
                ),
                TextField(
                  key: const ValueKey('desktop-group-desc'),
                  controller: descC,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'وصف (اختياري)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                DesktopCategorySelect(
                  keyPrefix: 'desktop-group-category',
                  value: choice,
                  onChanged: (v) => setS(() => choice = v),
                ),
                const SizedBox(height: 12),
                if (!needPlan)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const ValueKey('desktop-group-need-plan'),
                      onPressed: plans.isEmpty ? null : () => setS(() => needPlan = true),
                      icon: const Icon(Icons.card_membership_outlined, size: 18),
                      label: const Text('عندي شريحة اشتراك (الأسبوع المجاني استُخدم قبل كده)'),
                    ),
                  ),
                if (needPlan) ...[
                  const Text('شريحة الاشتراك *', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  if (plans.isEmpty)
                    const Text('تعذّر تحميل الشرائح. حدّث الصفحة وجرّب تاني.',
                        style: TextStyle(color: Colors.red, fontSize: 12.5))
                  else
                    Column(
                      children: plans.map((t) {
                        final id = (t['id'] ?? '').toString();
                        return RadioListTile<String>(
                          key: ValueKey('desktop-group-plan-$id'),
                          value: id,
                          groupValue: planId,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(_planLabel(t), style: const TextStyle(fontSize: 13)),
                          onChanged: busy ? null : (v) => setS(() => planId = v ?? ''),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    'الاشتراك بيتدفع من شاشة اشتراك المجموعة بعد الإنشاء (بوابة الدفع).',
                    style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              key: const ValueKey('desktop-create-group-submit'),
              onPressed: busy
                  ? null
                  : () async {
                      if (nameC.text.trim().length < 3) {
                        setS(() => error = 'اسم المجموعة 3 أحرف على الأقل');
                        return;
                      }
                      if (choice.isEmpty || choice.path.isEmpty) {
                        setS(() => error = 'اختر تصنيف المجموعة');
                        return;
                      }
                      final opt = CategoriesService.instance.cached.option(choice.groupId, choice.optionId);
                      if (opt?.freeText == true && choice.otherText.trim().isEmpty) {
                        setS(() => error = 'اكتب التصنيف في الخانة المخصصة');
                        return;
                      }
                      if (needPlan && planId.isEmpty) {
                        setS(() => error = 'اختر شريحة اشتراك');
                        return;
                      }
                      setS(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        final r = await DesktopActionsService.instance.call('createGroup', {
                          'name': nameC.text.trim(),
                          'description': descC.text.trim(),
                          ...choice.toFields(),
                          if (needPlan && planId.isNotEmpty) 'planId': planId,
                        });
                        if (ctx.mounted) Navigator.pop(ctx, r);
                      } catch (e) {
                        final msg = e is DesktopApiException ? e.message : 'تعذّر إنشاء المجموعة: $e';
                        final code = e is DesktopApiException ? (e.code ?? '') : '';
                        // السيرفر بيرفض إنشاء مجموعة من غير شريحة لو الأسبوع المجاني اتستخدم.
                        final wantsPlan = code == 'failed-precondition' ||
                            msg.contains('شريحة') ||
                            msg.contains('الأسبوع المجاني');
                        setS(() {
                          busy = false;
                          error = msg;
                          if (wantsPlan && !needPlan) needPlan = true;
                        });
                      }
                    },
              child: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('إنشاء'),
            ),
          ],
        ),
      ),
    );
    nameC.dispose();
    descC.dispose();
    if (mounted) setState(() => _creating = false);
    if (created == null || !mounted) return;
    final id = (created['groupId'] ?? created['id'] ?? '').toString();
    setState(() => _reload++);
    final needsPayment = created['paymentRequired'] == true ||
        created['needsPayment'] == true ||
        (created['status'] ?? '').toString() == 'pending_payment' ||
        (created['kind'] ?? '').toString() == 'paid';
    if (id.isEmpty) return;
    // سواء تجربة مجانية أو بشريحة، بنفتح شاشة المجموعة: الاشتراك المدفوع
    // بيتدفع من هناك (بوابة الدفع).
    context.push('/desktop-group/$id');
    if (needsPayment) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اتعملت المجموعة. كمّل دفع شريحة الاشتراك من «اشتراك المجموعة».')),
      );
    }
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
            IconButton(
              key: const ValueKey('desktop-new-group'),
              tooltip: 'مجموعة جديدة',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: _creating ? null : _createGroup,
            ),
            ...desktopAppBarActions(context),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'مجموعات أنشأتها'), Tab(text: 'مجموعات انضممت لها')]),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: DesktopCategoryFilter(
              keyPrefix: 'desktop-groups-filter',
              groupId: _groupId,
              optionId: _optionId,
              onChanged: (g, o) => setState(() {
                _groupId = g;
                _optionId = o;
                _reload++;
              }),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
          DesktopList(
            keyPrefix: 'desktop-groups-owned',
            embedded: true,
            title: 'مجموعات أنشأتها',
            emptyText: 'معملتش مجموعة لسه.',
            onTapItem: (item) => context.push('/desktop-group/${item.id}'),
            key: ValueKey('desktop-groups-owned-$_reload'),
            load: () async {
              final all = await DesktopApiService().feed(
                section: 'groups',
                categoryGroupId: _groupId,
                categoryOptionId: _optionId,
              );
              return _items(all['groups']).where((i) => _ownedBy(i.raw, _uid)).toList();
            },
          ),
          DesktopList(
            keyPrefix: 'desktop-groups-joined',
            embedded: true,
            title: 'مجموعات انضممت لها',
            emptyText: 'مش عضو في مجموعة لسه. الدعوات بتظهر في «دعواتي».',
            onTapItem: (item) => context.push('/desktop-group/${item.id}'),
            key: ValueKey('desktop-groups-joined-$_reload'),
            load: () async {
              final all = await DesktopApiService().feed(
                section: 'groups',
                categoryGroupId: _groupId,
                categoryOptionId: _optionId,
              );
              return _items(all['groups']).where((i) => !_ownedBy(i.raw, _uid)).toList();
            },
          ),
            ]),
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
  // تصنيفات `getCategories` لفلترة الاستفهامات بالمعرّفات.
  String _groupId = '';
  String _optionId = '';
  int _reload = 0;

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
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: DesktopCategoryFilter(
              keyPrefix: 'desktop-istifhams-filter',
              groupId: _groupId,
              optionId: _optionId,
              onChanged: (g, o) => setState(() {
                _groupId = g;
                _optionId = o;
                _reload++;
              }),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
          DesktopList(
            keyPrefix: 'desktop-istifhams-mine',
            embedded: true,
            title: 'استفهامات طرحتها',
            emptyText: 'مفيش استفهامات طرحتها لسه.',
            onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
            key: ValueKey('desktop-istifhams-mine-$_reload'),
            load: () async {
              // W-62/W-64: «طرحتها» بتيجي من قسم myRequests على السيرفر (كل الحالات،
              // مش المنشور بس). لو القسم لسه مش منشور بنرجع للفلترة على العميل.
              try {
                final mine = await DesktopApiService().feed(
                  section: 'myRequests',
                  categoryGroupId: _groupId,
                  categoryOptionId: _optionId,
                );
                return _items(mine['myRequests'] ?? mine['items']);
              } catch (_) {
                final all = await DesktopApiService().feed(
                  section: 'istifhams',
                  categoryGroupId: _groupId,
                  categoryOptionId: _optionId,
                );
                return _items(all['istifhams']).where((i) => _ownedBy(i.raw, _uid)).toList();
              }
            },
          ),
          DesktopList(
            keyPrefix: 'desktop-istifhams-all',
            embedded: true,
            title: 'جميع الاستفهامات',
            emptyText: 'مفيش استفهامات متاحة دلوقتي.',
            onTapItem: (item) => context.push('/desktop-istifham/${item.id}'),
            key: ValueKey('desktop-istifhams-all-$_reload'),
            load: () async => _items((await DesktopApiService().feed(
              section: 'openRequests',
              categoryGroupId: _groupId,
              categoryOptionId: _optionId,
            ))['openRequests']),
          ),
            ]),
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

/// «أعمالي»: `listMyWorks {}` → كل أعمال صاحب التوكن بأي حالة (مش المعتمد بس)،
/// مع زر يودّي على شاشة الرفع/الحذف.
class DesktopMyWorksScreen extends StatelessWidget {
  const DesktopMyWorksScreen({super.key});

  static String _statusLabel(String s) => switch (s) {
        'approved' || 'published' => 'منشور',
        'rejected' => 'مرفوض',
        'pending_approval' || 'pending' || 'under_review' => 'قيد المراجعة',
        'draft' => 'مسودة',
        _ => s.isEmpty ? 'مسودة' : s,
      };

  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-my-works',
        title: 'أعمالي',
        emptyText: 'مفيش أعمال ضفتها لسه.',
        onTapItem: (item) => context.push('/desktop-work/${item.id}'),
        extraActions: [
          IconButton(
            key: const ValueKey('desktop-my-works-upload'),
            tooltip: 'أضف عمل',
            icon: const Icon(Icons.add),
            onPressed: () => context.push('/desktop-my-works-upload'),
          ),
        ],
        load: () async {
          final r = await DesktopActionsService.instance.call('listMyWorks', const {});
          final raw = r['works'] ?? r['items'] ?? const [];
          if (raw is! List) return const <DesktopItem>[];
          return raw.whereType<Map>().map((m) {
            final d = Map<String, dynamic>.from(m);
            final status = (d['status'] ?? d['reviewStatus'] ?? '').toString();
            final reason = (d['rejectReason'] ?? d['rejectionReason'] ?? '').toString().trim();
            final views = d['views'];
            final cat = (d['categoryOpt'] ?? d['categorySub'] ?? d['category'] ?? '').toString().trim();
            final meta = [
              _statusLabel(status),
              if (cat.isNotEmpty) cat,
              if (views is num && views > 0) '$views مشاهدة',
              if (reason.isNotEmpty) 'سبب الرفض: $reason',
            ].join(' · ');
            return DesktopItem(
              id: (d['id'] ?? '').toString(),
              title: (d['title'] ?? '').toString().trim(),
              subtitle: _statusLabel(status),
              imageUrl: (d['coverUrl'] ?? '').toString().trim(),
              meta: meta,
              raw: d,
            );
          }).where((e) => e.id.isNotEmpty).toList();
        },
      );
}

/// ج-٩: «عروضي» بقت عناصر فيها زر «إلغاء الاستفهام» للعرض المقبول،
/// وبانر التقييد بيظهر فوق القايمة لو الحساب متقيّد.
class DesktopOffersScreen extends StatefulWidget {
  const DesktopOffersScreen({super.key});
  @override
  State<DesktopOffersScreen> createState() => _DesktopOffersScreenState();
}

class _DesktopOffersScreenState extends State<DesktopOffersScreen> {
  final _api = DesktopApiService();
  IstifhamRestriction _restriction = IstifhamRestriction.none;
  int _rev = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadRestriction();
  }

  Future<void> _loadRestriction() async {
    final r = await IstifhamRestriction.load();
    if (mounted) setState(() => _restriction = r);
  }

  static String _requestIdOf(DesktopItem item) => ['requestId', 'istifhamId', 'targetId']
      .map((k) => (item.raw[k] ?? '').toString().trim())
      .firstWhere((v) => v.isNotEmpty, orElse: () => '');

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _cancel(DesktopItem item) async {
    final rid = _requestIdOf(item);
    if (rid.isEmpty) {
      _snack('العرض ده مش مربوط باستفهام.');
      return;
    }
    final picked = await askIstifhamCancelReason(context);
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final r = await _api.cancelIstifham(
        requestId: rid,
        reasonCode: picked.code,
        reasonNote: picked.note,
      );
      final rest = IstifhamRestriction.from(r['restriction']);
      if (!mounted) return;
      setState(() {
        _rev++; // إعادة تحميل القايمة بعد الإلغاء
        if (rest.isActive) _restriction = rest;
      });
      _snack(rest.isActive ? 'اتلغى الاستفهام. ${rest.message}' : 'اتلغى الاستفهام، والحالة بقت «ملغي بواسطتك».');
    } on DesktopApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('تعذّر إلغاء الاستفهام. جرّب تاني.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DesktopList(
        key: ValueKey('desktop-offers-$_rev'),
        keyPrefix: 'desktop-offers',
        title: 'عروضي',
        emptyText: 'مفيش عروض قدمتها لسه.',
        header: _restriction.isActive ? IstifhamRestrictionBanner(restriction: _restriction) : null,
        trailing: (item) {
          final status = (item.raw['status'] ?? '').toString();
          if (status != 'accepted') return null;
          return TextButton.icon(
            key: ValueKey('desktop-cancel-offer-${item.id}'),
            onPressed: _busy ? null : () => _cancel(item),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('إلغاء الاستفهام', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFB91C1C)),
          );
        },
        // W-65: الضغط على العرض يفتح الاستفهام اللي العرض اتعمل عليه.
        onTapItem: (item) {
          final rid = _requestIdOf(item);
          if (rid.isEmpty) {
            _snack('العرض ده مش مربوط باستفهام.');
            return;
          }
          context.push('/desktop-istifham/$rid');
        },
        load: () async => _items((await DesktopApiService().feed(section: 'myOffers'))['myOffers']),
      );
}

/// ج-٩: «تصفح الطلبات» — بانر التقييد فوق القايمة، وتقديم العرض نفسه مقفول
/// في شاشة العرض (desktop_istifham_actions.dart).
class DesktopBrowseRequestsScreen extends StatefulWidget {
  const DesktopBrowseRequestsScreen({super.key});
  @override
  State<DesktopBrowseRequestsScreen> createState() => _DesktopBrowseRequestsScreenState();
}

class _DesktopBrowseRequestsScreenState extends State<DesktopBrowseRequestsScreen> {
  IstifhamRestriction _restriction = IstifhamRestriction.none;

  @override
  void initState() {
    super.initState();
    IstifhamRestriction.load().then((r) {
      if (mounted) setState(() => _restriction = r);
    });
  }

  @override
  Widget build(BuildContext context) => DesktopList(
        keyPrefix: 'desktop-browse-requests',
        title: 'طلبات الاستفهام',
        emptyText: 'مفيش طلبات مفتوحة دلوقتي.',
        header: _restriction.isActive ? IstifhamRestrictionBanner(restriction: _restriction) : null,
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
    _f = _loadAndPurge();
  }

  /// DSK-08: قبل ما نعرض التحميلات بنمسح اللي صلاحيته خلصت أو الكورس بقى مش
  /// مشترى. النداء بيروح للسيرفر، ولو فشل بنعرض اللي على الجهاز زي ما هو.
  Future<List<DownloadItem>> _loadAndPurge() async {
    final uid = AuthState.uid.value;
    try {
      final entitled = await DesktopActionsService.instance.purchasedCourseIds();
      await DownloadService.instance.purgeExpired(uid, entitledCourseIds: entitled);
    } catch (_) {}
    return DownloadService.instance.list(uid);
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('التحميلات'),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () => setState(() => _f = _loadAndPurge()),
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
                child: Text('مفيش ملفات محمّلة على الجهاز. افتح درس واضغط «نزّل للمشاهدة أوفالين».',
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
                        subtitle: Text('${(d.sizeBytes / 1048576).toStringAsFixed(1)} م.ب · أوفالين'),
                        // W-40: تشغيل من الملف المحلي على ويندوز (بدون إنترنت).
                        onTap: () => context.push(
                          '/downloads/play?title=${Uri.encodeQueryComponent(d.title)}&path=${Uri.encodeQueryComponent(d.filePath)}',
                        ),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'تشغيل',
                            onPressed: () => context.push(
                              '/downloads/play?title=${Uri.encodeQueryComponent(d.title)}&path=${Uri.encodeQueryComponent(d.filePath)}',
                            ),
                            icon: const Icon(Icons.play_circle_fill, color: AppColors.primaryDark),
                          ),
                          IconButton(
                            tooltip: 'مسح',
                            onPressed: () async {
                              await DownloadService.instance.delete(AuthState.uid.value, d.key);
                              if (!context.mounted) return;
                              setState(() => _f = DownloadService.instance.list(AuthState.uid.value));
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ]),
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
                const SizedBox(height: 16),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AskMeButton(
                    teacherId: widget.mufhemId,
                    onOpen: (chatId, _) => context.push('/desktop-messages?chat=$chatId'),
                  ),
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
                                key: ValueKey('desktop-mufhem-work-tile-${w['id']}'),
                                leading: const Icon(Icons.work_outline, color: AppColors.primaryDark),
                                title: Text((w['title'] ?? '').toString()),
                                subtitle: Text((w['category'] ?? '').toString()),
                                trailing: const Icon(Icons.chevron_left),
                                // W-29: الضغط بيفتح صفحة العمل (كان ListTile ميت بدون onTap).
                                onTap: () => context.push('/desktop-work/${w['id']}'),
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
  bool _opening = false;

  /// W-34: فتح فيديو العمل بجلسة موقّعة مربوطة بالجهاز، مع استئناف من آخر موضع.
  Future<void> _openVideo() async {
    setState(() => _opening = true);
    try {
      final deviceId = await DeviceLockService.deviceId();
      final res = await _api.workPlayback(workId: widget.workId, deviceId: deviceId);
      if (!mounted) return;
      if (res['allowed'] != true) {
        setState(() => _opening = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text((res['message'] ?? 'العمل مش متاح على سطح المكتب').toString()),
        ));
        return;
      }
      final url = (res['url'] ?? '').toString();
      if (url.isEmpty) {
        setState(() => _opening = false);
        return;
      }
      // W-35: استئناف من آخر موضع محفوظ.
      Duration? startAt;
      try {
        final sp = await SharedPreferences.getInstance();
        final pos = sp.getInt('work_pos_${widget.workId}') ?? 0;
        if (pos > 10) startAt = Duration(seconds: pos);
      } catch (_) {}
      final sessionId = (res['sessionId'] ?? '').toString();
      if (!mounted) return;
      setState(() => _opening = false);
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _WorkVideoScreen(
          workId: widget.workId,
          title: (_work['title'] ?? 'العمل').toString(),
          url: url,
          sessionId: sessionId,
          deviceId: deviceId,
          renewInMs: res['renewInMs'] is num ? (res['renewInMs'] as num).toInt() : 60000,
          startAt: startAt,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _opening = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DesktopApiException ? e.message : 'تعذّر فتح الفيديو: $e'),
      ));
    }
  }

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
          final mediaType = (_work['mediaType'] ?? 'video').toString();
          final isVideo = mediaType == 'video';
          final img = thumb.isNotEmpty ? thumb : (isVideo ? '' : media);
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
                // W-32/W-34: فيديو العمل بيتشغّل بجلسة موقّعة (مش رابط R2 عام)،
                // والصور بتتعرض مباشرة زي الأول.
                if (isVideo)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: _opening ? null : _openVideo,
                        icon: _opening
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.play_circle_fill),
                        label: Text(_opening ? 'بنجهّز الفيديو...' : 'شغّل الفيديو'),
                      ),
                    ),
                  ),
                if (img.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(img, height: 320, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                if (media.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          // لينك المشاركة: نفس مسار الويب للعمل.
                          final link = 'https://www.fahemt.online/work/${widget.workId}';
                          await Clipboard.setData(ClipboardData(text: link));
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('اتنسخ لينك العمل')),
                            );
                          }
                        },
                        icon: const Icon(Icons.link, size: 18),
                        label: const Text('انسخ لينك المشاركة'),
                      ),
                    ]),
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


/// W-34/W-35: مشغل فيديو العمل — جلسة موقّعة بتتجدد، وتتبع مشاهدة حقيقي،
/// واستئناف من آخر موضع، والعالمة المائية زي باقي الأسطح.
class _WorkVideoScreen extends StatefulWidget {
  const _WorkVideoScreen({
    required this.workId,
    required this.title,
    required this.url,
    required this.sessionId,
    required this.deviceId,
    required this.renewInMs,
    this.startAt,
  });

  final String workId;
  final String title;
  final String url;
  final String sessionId;
  final String deviceId;
  final int renewInMs;
  final Duration? startAt;

  @override
  State<_WorkVideoScreen> createState() => _WorkVideoScreenState();
}

class _WorkVideoScreenState extends State<_WorkVideoScreen> {
  final _api = DesktopApiService();
  final _key = GlobalKey<DesktopVideoSurfaceState>();
  Timer? _renewTimer;
  Timer? _watchTimer;
  Duration _lastPos = Duration.zero;

  @override
  void initState() {
    super.initState();
    _lastPos = widget.startAt ?? Duration.zero;
    final every = widget.renewInMs >= 15000 ? Duration(milliseconds: widget.renewInMs) : const Duration(minutes: 1);
    _renewTimer = Timer.periodic(every, (_) => _renew());
    // W-35: كل دقيقة بنبعت الثواني اللي اتشافت فعلاً.
    _watchTimer = Timer.periodic(const Duration(minutes: 1), (_) => _reportWatch());
  }

  @override
  void dispose() {
    _renewTimer?.cancel();
    _watchTimer?.cancel();
    _savePosition();
    super.dispose();
  }

  Future<void> _savePosition() async {
    try {
      final p = _key.currentState?.player;
      final pos = p?.state.position ?? _lastPos;
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('work_pos_${widget.workId}', pos.inSeconds);
    } catch (_) {}
  }

  Future<void> _reportWatch() async {
    final p = _key.currentState?.player;
    if (p == null || !p.state.playing) return;
    final now = p.state.position;
    var delta = (now - _lastPos).inSeconds;
    if (delta <= 0) return;
    if (delta > 180) delta = 180;
    _lastPos = now;
    try {
      await _api.reportWorkWatchTime(workId: widget.workId, seconds: delta);
    } catch (_) {}
  }

  Future<void> _renew() async {
    if (widget.sessionId.isEmpty) return;
    try {
      final res = await _api.call('renewDesktopPlayback', {
        'kind': 'work',
        'id': widget.workId,
        'itemId': widget.workId,
        'sessionId': widget.sessionId,
        'deviceId': widget.deviceId,
      });
      final url = (res['url'] ?? '').toString();
      if (url.isNotEmpty) await _key.currentState?.renew(url);
    } catch (_) {
      // فشل تجديد: الرابط الحالي بيكمل لحد ما يقف، والمستخدم يقدر يرجع ويعيد.
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopVideoSurface(
      key: _key,
      kind: 'work',
      title: widget.title,
      url: widget.url,
      startAt: widget.startAt,
      showWatermark: true,
      onClose: () => Navigator.of(context).maybePop(),
    );
  }
}
