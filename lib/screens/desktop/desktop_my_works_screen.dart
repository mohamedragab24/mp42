import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../desktop/desktop_layout.dart';
import '../../services/desktop_actions_service.dart';
import '../../services/desktop_api_service.dart';
import '../../services/media_upload.dart';
import '../../theme/app_theme.dart';

/// W-36: رفع/حذف أعمال المُفهّم من ويندوز (شاشة «أعمالي» للقراءة موجودة في desktop_hub_screens).
///
/// الرفع بيستخدم `createMediaUploadUrl` (kind: portfolio) ثم
/// `submitForReview {kind:'work', ...}`، والحذف بيمسح ملفات R2 بـ
/// `deletePortfolioMedia` الأول وبعدها المستند.
///
/// القراءة من `listMyWorks {}` → `{count, works:[{id, title, description, category,
/// categorySub, categoryOpt, status, reviewStatus, coverUrl, mediaUrl, mediaType,
/// desktopPlayback, rejectReason, views, createdAtMs}]}` — كل أعمال صاحب التوكن
/// بأي حالة (مش المعتمد بس). الحذف بـ`deletePortfolioMedia {id}` (بيقرا المفاتيح
/// من المستند على السيرفر)، والاحتياطي القديم `desktopFeed(section:"myWorks")`
/// لو الدالة مش منشورة.
class DesktopMyWorksUploadScreen extends StatefulWidget {
  const DesktopMyWorksUploadScreen({super.key});

  @override
  State<DesktopMyWorksUploadScreen> createState() => _DesktopMyWorksUploadScreenState();
}

class _DesktopMyWorksUploadScreenState extends State<DesktopMyWorksUploadScreen> {
  final _actions = DesktopActionsService.instance;
  final _api = DesktopApiService();

  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _msg(Object e) => e is DesktopApiException ? e.message : e.toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      List<Map<String, dynamic>> items = const [];
      try {
        final r = await _actions.call('listMyWorks', const {});
        items = (r['works'] ?? r['items'] ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      } catch (_) {
        // احتياطي لما `listMyWorks` مش منشورة: قسم `desktopFeed` الصحيح `myWorks` (مش `my-works`)،
        // وشكله مختلف ({id,title,subtitle,imageUrl,meta})، فبنوحّد مفاتيحه على شكل listMyWorks.
        final r = await _api.feed(section: 'myWorks');
        final raw = r['myWorks'] ?? r['items'] ?? r['works'];
        items = (raw is List ? raw : const [])
            .whereType<Map>()
            .map((e) {
              final m = Map<String, dynamic>.from(e);
              return <String, dynamic>{
                ...m,
                'status': (m['status'] ?? m['meta'] ?? '').toString(),
                'coverUrl': (m['coverUrl'] ?? m['imageUrl'] ?? '').toString(),
              };
            })
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _msg(e);
      });
    }
  }

  String _statusLabel(String s) => switch (s) {
        'approved' || 'published' => 'معتمد',
        'rejected' => 'مرفوض',
        'pending_approval' || 'pending' || 'under_review' => 'قيد المراجعة',
        'draft' => 'مسودة',
        _ => s.isEmpty ? 'مسودة' : s,
      };

  String _date(dynamic v) {
    final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (ms == null || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _add() async {
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _AddWorkDialog());
    if (result == null) return;
    _snack('بيترفع...');
    try {
      final video = File(result['videoPath'] as String);
      final videoName = video.uri.pathSegments.last;
      final videoType = videoName.toLowerCase().endsWith('.mov') ? 'video/quicktime' : 'video/mp4';
      final up = await MediaUpload.uploadFileWithKey(
        kind: 'portfolio',
        file: video,
        fileName: videoName,
        contentType: videoType,
      );
      String thumbUrl = '';
      String thumbKey = '';
      final thumbPath = (result['thumbPath'] ?? '') as String;
      if (thumbPath.isNotEmpty) {
        final thumb = File(thumbPath);
        final thumbName = thumb.uri.pathSegments.last;
        final tUp = await MediaUpload.uploadFileWithKey(
          kind: 'portfolio',
          file: thumb,
          fileName: thumbName,
          contentType: thumbName.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg',
        );
        thumbUrl = tUp.publicUrl;
        thumbKey = tUp.key;
      }
      await _actions.call('submitForReview', {
        'kind': 'work',
        'title': result['title'],
        'description': result['description'],
        'mediaType': 'video',
        'mediaUrl': up.publicUrl,
        'mediaKey': up.key,
        'thumbnailUrl': thumbUrl,
        'thumbKey': thumbKey,
      });
      _snack('العمل اترفع ومستني المراجعة.');
      await _load();
    } catch (e) {
      _snack('تعذّر رفع العمل: ${_msg(e)}');
    }
  }

  /// W-68: تعديل عمل موجود — الاسم والوصف (وتغيير المحتوى بيرجّعه للمراجعة على
  /// السيرفر). الميديا بتتغير من شاشة الرفع، مش من هنا.
  Future<void> _edit(Map<String, dynamic> w) async {
    final id = (w['id'] ?? '').toString();
    if (id.isEmpty) {
      _snack('مش قادر أحدد العمل.');
      return;
    }
    final titleCtrl = TextEditingController(text: (w['title'] ?? '').toString());
    final descCtrl = TextEditingController(text: (w['description'] ?? '').toString());
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل العمل'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'العنوان')),
            const SizedBox(height: 8),
            TextField(controller: descCtrl, maxLines: 4, decoration: const InputDecoration(labelText: 'الوصف')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('احفظ')),
        ],
      ),
    );
    final title = titleCtrl.text.trim();
    final desc = descCtrl.text.trim();
    titleCtrl.dispose();
    descCtrl.dispose();
    if (save != true) return;
    if (title.isEmpty) {
      _snack('العنوان مطلوب.');
      return;
    }
    try {
      await _actions.call('updatePortfolioWork', {
        'id': id,
        'title': title,
        'description': desc,
      });
      _snack('اتحفظ التعديل.');
      await _load();
    } catch (e) {
      _snack('تعذّر حفظ التعديل: ${_msg(e)}');
    }
  }

  Future<void> _delete(Map<String, dynamic> w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف العمل'),
        content: const Text('هيتشال الفيديو من التخزين والعمل من بروفايلك. متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    final id = (w['id'] ?? '').toString();
    if (id.isEmpty) {
      _snack('مش قادر أحدد العمل.');
      return;
    }
    try {
      // الشكل الجديد: `{id}` بس — السيرفر بيقرا مفاتيح الملفات من المستند.
      await _actions.call('deletePortfolioMedia', {'id': id});
      _snack('اتمسح العمل.');
      await _load();
    } catch (e) {
      _snack('تعذّر الحذف: ${_msg(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DesktopDetailScaffold(
      appBar: AppBar(
        title: const Text('أعمالي'),
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton.icon(
              key: const ValueKey('desktop-my-works-add'),
              onPressed: _loading ? null : _add,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('أضف عمل'),
            ),
          ),
        ],
      ),
      body: Builder(builder: (context) {
        if (_loading) return const Center(child: CircularProgressIndicator());
        if (_error != null) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ]),
          );
        }
        if (_items.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('مفيش أعمال لسه. اضغط «أضف عمل» وارفع فيديو من الجهاز.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final w = _items[i];
            final status = (w['status'] ?? w['reviewStatus'] ?? '').toString();
            final reason = (w['rejectReason'] ?? w['rejectionReason'] ?? w['reviewNote'] ?? '').toString();
            final cover = (w['coverUrl'] ?? '').toString().trim();
            final views = w['views'];
            final created = _date(w['createdAtMs']);
            return Card(
              key: ValueKey('desktop-my-work-${w['id']}'),
              child: ListTile(
                leading: cover.isEmpty
                    ? const Icon(Icons.movie_outlined, color: AppColors.primaryDark)
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          width: 56,
                          height: 40,
                          child: Image.network(cover, fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(Icons.movie_outlined, color: AppColors.primaryDark)),
                        ),
                      ),
                title: Text((w['title'] ?? 'عمل').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text([
                  _statusLabel(status),
                  if (views is num && views > 0) '$views مشاهدة',
                  if (created.isNotEmpty) created,
                  if (reason.isNotEmpty) 'سبب الرفض: $reason',
                ].join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    key: ValueKey('desktop-my-work-edit-${w['id']}'),
                    tooltip: 'تعديل',
                    onPressed: () => _edit(w),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'فتح',
                    onPressed: () => context.push('/desktop-work/${w['id']}'),
                    icon: const Icon(Icons.open_in_new),
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    onPressed: () => _delete(w),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ]),
              ),
            );
          },
        );
      }),
    );
  }
}

class _AddWorkDialog extends StatefulWidget {
  const _AddWorkDialog();

  @override
  State<_AddWorkDialog> createState() => _AddWorkDialogState();
}

class _AddWorkDialogState extends State<_AddWorkDialog> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  String _videoPath = '';
  String _thumbPath = '';

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickVideo() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    final p = r?.files.single.path;
    if (p != null) setState(() => _videoPath = p);
  }

  Future<void> _pickThumb() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image);
    final p = r?.files.single.path;
    if (p != null) setState(() => _thumbPath = p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('عمل جديد'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'العنوان')),
          const SizedBox(height: 8),
          TextField(controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(
              onPressed: _pickVideo,
              icon: const Icon(Icons.video_file_outlined),
              label: Text(_videoPath.isEmpty ? 'اختر فيديو' : 'تم اختيار الفيديو'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _pickThumb,
              icon: const Icon(Icons.image_outlined),
              label: Text(_thumbPath.isEmpty ? 'صورة مصغّرة' : 'تم اختيار الصورة'),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty || _videoPath.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('العنوان والفيديو مطلوبين.')),
              );
              return;
            }
            Navigator.pop(context, {
              'title': _title.text.trim(),
              'description': _desc.text.trim(),
              'videoPath': _videoPath,
              'thumbPath': _thumbPath,
            });
          },
          child: const Text('ارفع'),
        ),
      ],
    );
  }
}
