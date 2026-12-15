import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/cache.dart';
import '../core/common.dart';
import '../core/library.dart';
import 'player_page.dart';
import 'style.dart';

/// 媒体库：导入/拖放 mpkg、封面列表、导出、设置。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.store, required this.cache, required this.settings, this.initialMpkgPath});
  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;
  final String? initialMpkgPath;
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _dragging = false, _busy = false;
  double _progress = 0;
  String _label = '';
  StreamSubscription<String>? _openSub;

  @override
  void initState() {
    super.initState();
    _openSub = OpenRequestChannel.onOpen.listen((path) {
      if (mounted) unawaited(_importAndPlay(File(path)));
    });
    final initial = widget.initialMpkgPath ?? OpenRequestChannel.takeInitialPath();
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_importAndPlay(File(initial)));
      });
    }
  }

  @override
  void dispose() {
    _openSub?.cancel();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _setBusy(bool busy, [String label = '', double progress = 0]) {
    if (!mounted) return;
    setState(() {
      _busy = busy;
      _label = label;
      _progress = progress;
    });
  }

  Future<void> _pickFiles() async {
    try {
      if (Platform.isAndroid) {
        // Android：走 MainActivity 的系统文档选择器（流式复制），不走 file_selector
        // ——它在 Android 上会把整个文件读进 byte[]，大封包直接 OOM 闪退。
        // SAF 给不了 .mpkg 扩展名过滤，选完后由解析器校验文件头。
        for (final path in await OpenRequestChannel.pickMpkg()) {
          if (!mounted) return;
          debugPrint('[mpkg] picked: $path');
          await _import(File(path), requireExt: false);
        }
        return;
      }
      const group = XTypeGroup(label: 'Wallpaper Engine 封包', extensions: ['mpkg']);
      for (final f in await openFiles(acceptedTypeGroups: [group])) {
        if (!mounted) return;
        await _import(File(f.path));
      }
    } catch (e) {
      _toast('选择文件失败：$e');
    }
  }

  Future<LibraryEntry?> _import(File file, {bool autoOpen = false, bool requireExt = true}) async {
    if (_busy) return null;
    if (requireExt && !p.basename(file.path).toLowerCase().endsWith('.mpkg')) {
      _toast('只支持 .mpkg 文件：${p.basename(file.path)}');
      return null;
    }
    if (!await file.exists()) {
      _toast('文件不存在：${file.path}');
      return null;
    }
    _setBusy(true, '解包 ${p.basename(file.path)}');
    try {
      final result = await widget.cache.prepare(file, onProgress: (v) {
        if (mounted) setState(() => _progress = v);
      });
      // 保护刚解出来的这一组：超大单文件可能本身就超过缓存上限。
      if (!result.fromCache) unawaited(widget.cache.enforceLimit(protectPath: result.videoPath));
      final st = await file.stat();
      final now = DateTime.now().millisecondsSinceEpoch;
      final entry = LibraryEntry(
        id: stableIdFor(file.path, st.size, st.modified.millisecondsSinceEpoch),
        mpkgPath: file.path, title: result.title, sizeBytes: st.size, modifiedMs: st.modified.millisecondsSinceEpoch,
        videoPath: result.videoPath, videoBytes: result.videoBytes, previewPath: result.previewPath,
        addedAtMs: now, lastPlayedAtMs: autoOpen ? 0 : now,
      );
      final old = widget.store.byId(entry.id);
      final saved = await widget.store.upsert(old == null ? entry : entry.copyWith(lastPositionMs: old.lastPositionMs, durationMs: old.durationMs));
      if (!autoOpen) _toast(result.fromCache ? '已缓存，秒开：${result.title}' : '已导入：${result.title}');
      return saved;
    } catch (e) {
      debugPrint('[mpkg] import failed: $e');
      _toast(_human(e));
      return null;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> _importAndPlay(File file) async {
    // Android intent 过来的文件由系统/分享面板挑选，扩展名不可靠，交给解析器校验。
    final entry = await _import(file, autoOpen: true, requireExt: Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    if (entry != null && mounted) await _open(entry);
  }

  Future<void> _open(LibraryEntry entry) async {
    _setBusy(true, '准备 ${entry.title}');
    try {
      PrepareResult r;
      if (await entry.mpkgFile.exists()) {
        r = await widget.cache.prepare(entry.mpkgFile, onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        });
      } else {
        // 原始封包被移动/删除，但缓存里的视频还在：直接用缓存播，不让条目变成死链。
        final v = File(entry.videoPath);
        if (await v.exists() && await v.length() > 0) {
          r = PrepareResult(
            videoPath: entry.videoPath, title: entry.title, entryNames: const [],
            videoBytes: entry.videoBytes, previewPath: entry.previewPath,
          );
        } else {
          _setBusy(false);
          _toast('原始封包已丢失且没有缓存，请重新导入：${p.basename(entry.mpkgPath)}');
          return;
        }
      }
      if (!mounted) return;
      _setBusy(false);
      final refreshed = entry.copyWith(
        videoPath: r.videoPath, videoBytes: r.videoBytes, previewPath: r.previewPath,
        clearPreview: r.previewPath == null, lastPlayedAtMs: 0,
      );
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlayerPage(entry: refreshed, store: widget.store, settings: widget.settings)));
    } catch (e) {
      _toast(_human(e));
      _setBusy(false);
    }
  }

  Future<void> _export(LibraryEntry entry, {required bool all}) async {
    _setBusy(true, all ? '导出全部素材' : '导出 mp4');
    try {
      final name = _safeName(entry.title);
      void progress(double v) {
        if (mounted) setState(() => _progress = v);
      }
      if (Platform.isAndroid) {
        await _exportToGallery(entry, name, all, progress);
        return;
      }
      String? target;
      if (!all) {
        final loc = await getSaveLocation(suggestedName: '$name.mp4', acceptedTypeGroups: const [XTypeGroup(label: 'MP4 视频', extensions: ['mp4'])]);
        if (loc == null) return; // 用户取消
        target = loc.path;
      }
      final docs = await getApplicationDocumentsDirectory();
      final outDir = Directory(p.join(docs.path, 'mpkg_exports', name))..createSync(recursive: true);
      if (all) {
        final n = await widget.cache.exportAll(entry.mpkgFile, outDir, onProgress: progress);
        _toast('已导出 $n 个文件到 ${outDir.path}');
      } else {
        final path = await widget.cache.exportVideo(entry.mpkgFile, target ?? p.join(outDir.path, '$name.mp4'), onProgress: progress);
        _toast('已导出 ${p.basename(path)}');
      }
    } catch (e) {
      _toast(_human(e));
    } finally {
      _setBusy(false);
    }
  }

  /// Android：交给系统相册（MediaStore）。mp4 → Movies/mpkg Player，图片 → Pictures/mpkg Player。
  Future<void> _exportToGallery(LibraryEntry entry, String name, bool all, void Function(double) progress) async {
    final tmpRoot = await getTemporaryDirectory();
    if (!all) {
      // 单导出 mp4：优先用已解好的缓存视频，不再重复复制一份到临时目录。
      var src = entry.videoPath;
      if (!await File(src).exists()) {
        final out = p.join(tmpRoot.path, 'mpkg_gallery_$name.mp4');
        await widget.cache.exportVideo(entry.mpkgFile, out, onProgress: progress);
        src = out;
      }
      await OpenRequestChannel.addToGallery(src, 'video/mp4', name: '$name.mp4');
      _toast('已保存到相册：Movies/mpkg Player/$name.mp4');
      return;
    }
    final tmpDir = Directory(p.join(tmpRoot.path, 'mpkg_gallery_export'));
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    tmpDir.createSync(recursive: true);
    await widget.cache.exportAll(entry.mpkgFile, tmpDir, onProgress: progress);
    var saved = 0, failed = 0;
    final others = <File>[];
    for (final f in tmpDir.listSync(recursive: true).whereType<File>()) {
      final mime = _mimeFor(f.path);
      if (mime == null) {
        others.add(f);
        continue;
      }
      try {
        await OpenRequestChannel.addToGallery(f.path, mime);
        saved++;
      } catch (_) {
        failed++;
      }
    }
    String extra = '';
    if (others.isNotEmpty) {
      // 非媒体文件（project.json 等）仍放到应用专属 Downloads，不进相册。
      final docs = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final outDir = Directory(p.join(docs.path, 'mpkg_exports', name))..createSync(recursive: true);
      for (final f in others) {
        final dst = File(p.join(outDir.path, p.relative(f.path, from: tmpDir.path)));
        dst.parent.createSync(recursive: true);
        f.copySync(dst.path);
      }
      extra = '，${others.length} 个其它素材在 ${outDir.path}';
    }
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
    _toast('已保存 $saved 个媒体到相册（Movies / Pictures · mpkg Player）${failed > 0 ? '，$failed 个失败' : ''}$extra');
  }

  /// 按扩展名给相册用的 MIME；不是图片/视频返回 null。
  String? _mimeFor(String path) {
    final l = path.toLowerCase();
    if (l.endsWith('.mp4')) return 'video/mp4';
    if (l.endsWith('.m4v')) return 'video/x-m4v';
    if (l.endsWith('.webm')) return 'video/webm';
    if (l.endsWith('.mov')) return 'video/quicktime';
    if (l.endsWith('.mkv')) return 'video/x-matroska';
    if (l.endsWith('.gif')) return 'image/gif';
    if (l.endsWith('.png')) return 'image/png';
    if (l.endsWith('.jpg') || l.endsWith('.jpeg')) return 'image/jpeg';
    if (l.endsWith('.webp')) return 'image/webp';
    return null;
  }

  Future<void> _remove(LibraryEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从媒体库移除？'),
        content: Text('只移除记录与缓存，不会删除原始文件：\n${entry.mpkgPath}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('移除')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.store.remove(entry.id);
    // 整组清理缓存（mp4 + 封面 + json），别只删 mp4 留一堆孤儿文件。
    await widget.cache.deleteGroup(entry.videoPath);
    // Android 导入时复制进 files/mpkg_inbox 的那份副本也一起清掉（原始文件不动）。
    if (entry.mpkgPath.replaceAll('\\', '/').contains('mpkg_inbox')) {
      try {
        final src = File(entry.mpkgPath);
        if (await src.exists()) await src.delete();
      } catch (_) {}
    }
  }

  String _human(Object e) => e.toString().replaceFirst(RegExp(r'^(MpkgException|Exception): '), '');
  String _safeName(String v) {
    final s = v.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
    return s.isEmpty ? 'mpkg_export' : s;
  }

  Future<void> _showSettings() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppPalette.of(context).sheet,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _SettingsSheet(cache: widget.cache, settings: widget.settings, onMessage: _toast),
  );

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(gradient: pageGradient(p)),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          toolbarHeight: 66,
          title: Row(children: [
            const Text('mpkg Player'),
            const SizedBox(width: 8),
            Container(width: 5, height: 5, decoration: BoxDecoration(color: p.pink, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(p.isNight ? 'NIGHT EDITION' : 'PASTEL EDITION', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, letterSpacing: 2, color: p.faint)),
              ),
            ),
          ]),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: IconButton(
                onPressed: () => widget.settings.setNightMode(!p.isNight),
                icon: Icon(p.isNight ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 19),
                tooltip: p.isNight ? '切换到日间主题' : '切换到夜间主题',
                style: IconButton.styleFrom(backgroundColor: p.chipBg, foregroundColor: p.ink),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4, left: 2),
              child: IconButton.filled(
                onPressed: _busy ? null : _pickFiles,
                icon: const Icon(Icons.add, size: 22),
                tooltip: '导入 mpkg',
                style: IconButton.styleFrom(backgroundColor: p.pinkDeep, foregroundColor: Theme.of(context).colorScheme.onPrimary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: IconButton(
                onPressed: _showSettings,
                icon: const Icon(Icons.tune, size: 21),
                tooltip: '设置',
                style: IconButton.styleFrom(backgroundColor: p.chipBg, foregroundColor: p.ink),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_busy) _busyBar(),
            Expanded(
              child: DropTarget(
                onDragEntered: (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: (d) async {
                  setState(() => _dragging = false);
                  final files = d.files.length == 1 ? d.files : const <XFile>[];
                  for (final f in d.files) {
                    final e = await _import(File(f.path));
                    if (e != null && files.isNotEmpty) await _open(e);
                  }
                },
                child: Container(
                  decoration: _dragging ? BoxDecoration(border: Border.all(color: p.pinkDeep, width: 2)) : null,
                  child: AnimatedBuilder(
                    animation: widget.store,
                    builder: (ctx, _) => Column(children: [
                      _hero(p),
                      Expanded(child: widget.store.entries.isEmpty ? _empty(p) : _list(ctx, p)),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 宣传片式头图区：kicker + 大标题 + 副标题 + pill 标签。
  Widget _hero(AppPalette p) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Kicker('THE PLAYER FOR .MPKG'),
      const SizedBox(height: 10),
      Text('打开。播放。', style: TextStyle(color: p.ink, fontSize: 40, height: 1.04, fontWeight: FontWeight.w800, letterSpacing: -1.6)),
      Text('就这么简单。', style: TextStyle(color: p.muted, fontSize: 17, height: 1.5, fontWeight: FontWeight.w500, letterSpacing: .8)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        const PillTag('拖入'),
        const PillTag('双击'),
        const PillTag('即刻开播'),
        PillTag(Platform.isAndroid ? 'ANDROID' : 'WINDOWS', dot: p.mint),
      ]),
    ]),
  );

  Widget _busyBar() => Builder(builder: (context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 2, 22, 8),
      child: Row(children: [
        Expanded(child: Text(_label, style: TextStyle(fontSize: 12, color: p.muted))),
        const SizedBox(width: 10),
        SizedBox(width: 110, child: PastelBar(value: _progress > 0 ? _progress : .06, height: 5)),
        const SizedBox(width: 10),
        Text('${(_progress * 100).clamp(0, 100).toStringAsFixed(0)}%', style: TextStyle(fontSize: 12, color: p.muted, fontWeight: FontWeight.w600)),
      ]),
    );
  });

  Widget _empty(AppPalette p) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
        decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(28), border: Border.all(color: p.cardBorder), boxShadow: softShadow(p)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(gradient: softGradient(p), shape: BoxShape.circle),
            child: Icon(Icons.movie_outlined, size: 34, color: p.ink),
          ),
          const SizedBox(height: 18),
          Text('拖入 .mpkg 封包，或点右上角 + 导入', textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.2)),
          const SizedBox(height: 8),
          Text(
            Platform.isAndroid ? '从文件管理器选择 Wallpaper Engine 导出的 .mpkg' : '支持直接把多个 .mpkg 拖进窗口；双击关联的 .mpkg 也会直接播放',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.6),
          ),
        ]),
      ),
    ),
  );

  Widget _list(BuildContext context, AppPalette p) {
    // 排序只做一次：之前每个 item 都调 entries（内部排序）是 O(n²logn) 的无谓开销。
    final entries = widget.store.entries;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) => _tile(entries[i], p),
    );
  }

  Widget _tile(LibraryEntry e, AppPalette p) {
    final preview = e.previewPath;
    Widget fallback() => Container(color: p.softA, child: Icon(Icons.videocam_outlined, color: p.muted));
    return Container(
      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: p.cardBorder), boxShadow: softShadow(p)),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _busy ? null : () => _open(e),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 104,
                  height: 60,
                  child: preview != null && File(preview).existsSync()
                      ? Image.file(File(preview), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback())
                      : fallback(),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -.2)),
                  const SizedBox(height: 4),
                  Text(
                    '${(e.videoBytes / 1048576).toStringAsFixed(1)} MB'
                    '${e.durationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: e.durationMs))}' : ''}'
                    '${e.lastPositionMs > 3000 ? ' · 已看到 ${formatDuration(Duration(milliseconds: e.lastPositionMs))}' : ''}',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  if (e.durationMs > 0) ...[
                    const SizedBox(height: 8),
                    PastelBar(value: e.progressFraction, height: 4, track: p.barTrack),
                  ],
                ]),
              ),
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: Icon(Icons.more_vert, color: p.faint, size: 20),
                onSelected: (v) => switch (v) { 'open' => _open(e), 'mp4' => _export(e, all: false), 'all' => _export(e, all: true), _ => _remove(e) },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'open', child: Text('播放')),
                  PopupMenuItem(value: 'mp4', child: Text('导出 mp4')),
                  PopupMenuItem(value: 'all', child: Text('导出全部素材')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'remove', child: Text('从库中移除')),
                ],
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 设置面板：夜间主题、硬解开关、默认音量、缓存占用与清理。
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.cache, required this.settings, required this.onMessage});
  final MpkgCache cache;
  final AppSettings settings;
  final void Function(String) onMessage;
  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  CacheStats? _stats;

  @override
  void initState() {
    super.initState();
    widget.cache.stats().then((s) {
      if (mounted) setState(() => _stats = s);
    });
  }

  Future<void> _clean({required bool all}) async {
    final removed = all ? await widget.cache.clear() : await widget.cache.enforceLimit();
    if (mounted) Navigator.of(context).pop();
    widget.onMessage(all ? '已清空缓存（$removed 项）' : (removed == 0 ? '未超过上限，无需清理' : '已按最近访问时间清理 $removed 个缓存文件'));
  }

  String _bytes(int n) => n >= 1 << 30 ? '${(n / (1 << 30)).toStringAsFixed(1)} GB' : '${(n / (1 << 20)).toStringAsFixed(0)} MB';

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    final p = AppPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 28 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Kicker(p.isNight ? 'NIGHT SETTINGS' : 'PLAYER SETTINGS'),
        const SizedBox(height: 8),
        Text('播放设置', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: -.5)),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.settings.hardwareDecoding,
          onChanged: (v) async {
            await widget.settings.setHardwareDecoding(v);
            if (mounted) setState(() {});
          },
          title: Text('硬件解码（hwdec=auto-safe）', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: Text('4K 必开；出现花屏/黑屏时关闭走软解', style: TextStyle(color: p.muted, fontSize: 12)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.settings.nightMode,
          onChanged: (v) async {
            await widget.settings.setNightMode(v);
            if (mounted) setState(() {});
          },
          title: Text('夜间主题（浅蓝 + 浅粉，低亮度）', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: Text('夜里看片不刺眼：压暗背景和文字亮度，强调色换成夜蓝 + 浅粉', style: TextStyle(color: p.muted, fontSize: 12)),
        ),
        Text('默认音量 ${widget.settings.volume.toStringAsFixed(0)}', style: TextStyle(fontSize: 13, color: p.muted)),
        Slider(
          min: 0,
          max: 100,
          divisions: 20,
          value: widget.settings.volume.clamp(0, 100),
          onChanged: (v) async {
            await widget.settings.setVolume(v);
            if (mounted) setState(() {});
          },
        ),
        const Divider(height: 26),
        Text(s == null ? '正在统计缓存…' : '缓存 ${_bytes(s.bytes)} / ${_bytes(s.limitBytes)} · ${s.packages} 个封包', style: TextStyle(fontSize: 13, color: p.muted)),
        const SizedBox(height: 8),
        PastelBar(value: s?.fraction ?? 0, height: 5, track: p.barTrack),
        const SizedBox(height: 14),
        Row(children: [
          OutlinedButton.icon(
            onPressed: () => _clean(all: false),
            icon: const Icon(Icons.cleaning_services_outlined, size: 18),
            label: const Text('按上限清理'),
            style: OutlinedButton.styleFrom(foregroundColor: p.ink, side: BorderSide(color: p.barTrack), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
          ),
          const SizedBox(width: 12),
          TextButton(onPressed: () => _clean(all: true), child: Text('清空缓存', style: TextStyle(color: p.pinkDeep, fontWeight: FontWeight.w600))),
        ]),
      ]),
    );
  }
}
