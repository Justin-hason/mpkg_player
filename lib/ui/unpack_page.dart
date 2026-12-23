import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/common.dart';
import '../core/unpack.dart';
import '../core/unpack_store.dart';
import 'style.dart';

/// 默认输出根目录：Windows = 文档 / mpkg_unpacked；Android = 应用专属 Downloads / mpkg_unpacked。
Future<Directory> defaultUnpackRoot() async {
  Directory base;
  if (Platform.isAndroid) {
    base = (await getDownloadsDirectory()) ?? await getApplicationDocumentsDirectory();
  } else {
    base = await getApplicationDocumentsDirectory();
  }
  return Directory(p.join(base.path, 'mpkg_unpacked'));
}

String _human(Object e) => e.toString().replaceFirst(RegExp(r'^(MpkgException|Exception): '), '');

/// 主页面：导入 / 拖放 .mpkg、解包记录列表、解包详情、设置。
class UnpackPage extends StatefulWidget {
  const UnpackPage({super.key, required this.store, required this.settings, this.initialMpkgPath});
  final UnpackStore store;
  final AppSettings settings;
  final String? initialMpkgPath;
  @override
  State<UnpackPage> createState() => _UnpackPageState();
}

class _UnpackPageState extends State<UnpackPage> {
  bool _dragging = false;
  StreamSubscription<String>? _openSub;

  @override
  void initState() {
    super.initState();
    _openSub = OpenRequestChannel.onOpen.listen((path) {
      if (mounted) unawaited(_importAndOpen(File(path)));
    });
    final initial = widget.initialMpkgPath ?? OpenRequestChannel.takeInitialPath();
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_importAndOpen(File(initial)));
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

  Future<void> _pickFiles() async {
    try {
      if (Platform.isAndroid) {
        // Android：走 MainActivity 的系统文档选择器（流式复制），不走 file_selector
        // ——它在 Android 上会把整个文件读进 byte[]，大封包会 OOM。
        final picked = OpenRequestChannel.pickMpkg();
        final paths = await picked;
        UnpackRecord? last;
        for (final path in paths) {
          if (!mounted) return;
          last = await _import(File(path), requireExt: false);
        }
        if (mounted && paths.length == 1 && last != null) await _showUnpackSheet(last);
        return;
      }
      const group = XTypeGroup(label: 'Wallpaper Engine 封包', extensions: ['mpkg']);
      final files = await openFiles(acceptedTypeGroups: [group]);
      UnpackRecord? last;
      for (final f in files) {
        if (!mounted) return;
        last = await _import(File(f.path));
      }
      if (mounted && files.length == 1 && last != null) await _showUnpackSheet(last);
    } catch (e) {
      _toast('选择文件失败：$e');
    }
  }

  /// 只读取封包目录与标题，登记一条记录；不解包、不修改任何文件。
  Future<UnpackRecord?> _import(File file, {bool requireExt = true}) async {
    if (requireExt && !p.basename(file.path).toLowerCase().endsWith('.mpkg')) {
      _toast('只支持 .mpkg 文件：${p.basename(file.path)}');
      return null;
    }
    if (!await file.exists()) {
      _toast('文件不存在：${file.path}');
      return null;
    }
    try {
      final info = inspectMpkgSync(file, fallbackTitle: p.basenameWithoutExtension(file.path));
      final st = await file.stat();
      final now = DateTime.now().millisecondsSinceEpoch;
      final rec = UnpackRecord(
        id: stableIdFor(file.path, st.size, st.modified.millisecondsSinceEpoch),
        mpkgPath: file.path,
        title: info.title,
        sizeBytes: st.size,
        modifiedMs: st.modified.millisecondsSinceEpoch,
        entryCount: info.entryCount,
        totalBytes: info.totalBytes,
        addedAtMs: now,
      );
      final saved = await widget.store.upsert(rec);
      _toast('已读取：${info.title}（${info.entryCount} 个条目）');
      return saved;
    } catch (e) {
      debugPrint('[mpkg] inspect failed: $e');
      _toast(_human(e));
      return null;
    }
  }

  Future<void> _importAndOpen(File file) async {
    // Android intent 过来的文件由系统/分享面板挑选，扩展名不可靠，交给解析器校验。
    final rec = await _import(file, requireExt: Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    if (rec != null && mounted) await _showUnpackSheet(rec);
  }

  Future<void> _remove(UnpackRecord rec) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从记录移除？'),
        content: Text('只移除记录，不会删除原始封包，也不会删除已解包的文件：\n${rec.mpkgPath}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('移除')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.store.remove(rec.id);
    // Android 导入时复制进 files/mpkg_inbox 的那份副本也一起清掉（原始文件不动）。
    if (rec.mpkgPath.replaceAll('\\', '/').contains('mpkg_inbox')) {
      try {
        final src = File(rec.mpkgPath);
        if (await src.exists()) await src.delete();
      } catch (_) {}
    }
  }

  Future<void> _showUnpackSheet(UnpackRecord rec) => showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppPalette.of(context).sheet,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _UnpackSheet(record: rec, store: widget.store, onMessage: _toast),
  );

  Future<void> _showSettings() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppPalette.of(context).sheet,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _SettingsSheet(settings: widget.settings, store: widget.store, onMessage: _toast),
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
            const Text('mpkg Unpacker'),
            const SizedBox(width: 8),
            Container(width: 5, height: 5, decoration: BoxDecoration(color: p.pink, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(p.isNight ? 'NIGHT' : 'PASTEL', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, letterSpacing: 2, color: p.faint)),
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
                onPressed: _pickFiles,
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
        body: DropTarget(
            onDragEntered: (_) => setState(() => _dragging = true),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (d) async {
              setState(() => _dragging = false);
              UnpackRecord? last;
              for (final f in d.files) {
                if (!mounted) return;
                last = await _import(File(f.path));
              }
              if (mounted && d.files.length == 1 && last != null) await _showUnpackSheet(last);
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
    );
  }

  /// 宣传片式头图区：kicker + 大标题 + 副标题 + pill 标签（复刻当前版本 UI）。
  Widget _hero(AppPalette p) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Kicker('THE UNPACKER FOR .MPKG'),
      const SizedBox(height: 10),
      Text('打开。解包。', style: TextStyle(color: p.ink, fontSize: 40, height: 1.04, fontWeight: FontWeight.w800, letterSpacing: -1.6)),
      Text('只解包，原样落盘。', style: TextStyle(color: p.muted, fontSize: 17, height: 1.5, fontWeight: FontWeight.w500, letterSpacing: .8)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        const PillTag('拖入'),
        const PillTag('双击'),
        const PillTag('原样解包'),
        PillTag(Platform.isAndroid ? 'ANDROID' : 'WINDOWS', dot: p.mint),
      ]),
    ]),
  );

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
            child: Icon(Icons.folder_zip_outlined, size: 34, color: p.ink),
          ),
          const SizedBox(height: 18),
          Text('拖入 .mpkg 封包，或点右上角 + 导入', textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.2)),
          const SizedBox(height: 8),
          Text(
            Platform.isAndroid ? '从文件管理器选择 Wallpaper Engine 导出的 .mpkg，只解包，不播放' : '支持直接把多个 .mpkg 拖进窗口；只把封包内容原样写出，不播放、不转码',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.6),
          ),
        ]),
      ),
    ),
  );

  Widget _list(BuildContext context, AppPalette p) {
    final entries = widget.store.entries;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 28),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) => _tile(entries[i], p),
    );
  }

  Widget _tile(UnpackRecord e, AppPalette p) {
    return Container(
      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: p.cardBorder), boxShadow: softShadow(p)),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showUnpackSheet(e),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 104,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: softGradient(p), borderRadius: BorderRadius.circular(16)),
                child: Icon(Icons.folder_zip_outlined, color: p.muted, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -.2)),
                  const SizedBox(height: 4),
                  Text(
                    '${formatBytes(e.sizeBytes)} · ${e.entryCount} 个条目 · ${e.hasOutput ? '已解包' : '待解包'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  if (e.hasOutput) ...[
                    const SizedBox(height: 8),
                    PastelBar(value: 1, height: 4, track: p.barTrack),
                  ],
                ]),
              ),
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: Icon(Icons.more_vert, color: p.faint, size: 20),
                onSelected: (v) async {
                  switch (v) {
                    case 'unpack':
                      await _showUnpackSheet(e);
                    case 'folder':
                      if (e.hasOutput) {
                        try {
                          if (Platform.isWindows) {
                            await Process.start('explorer.exe', [e.lastOutputDir!], mode: ProcessStartMode.detached);
                          } else {
                            _toast('输出位置：${e.lastOutputDir}');
                          }
                        } catch (err) {
                          _toast('打开文件夹失败：$err');
                        }
                      }
                    case 'remove':
                      await _remove(e);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'unpack', child: Text('查看 / 解包')),
                  if (e.hasOutput) const PopupMenuItem(value: 'folder', child: Text('打开输出文件夹')),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'remove', child: Text('从记录移除')),
                ],
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 解包详情面板：条目列表、输出位置、开始解包、进度与结果。
class _UnpackSheet extends StatefulWidget {
  const _UnpackSheet({required this.record, required this.store, required this.onMessage});
  final UnpackRecord record;
  final UnpackStore store;
  final void Function(String) onMessage;
  @override
  State<_UnpackSheet> createState() => _UnpackSheetState();
}

class _UnpackSheetState extends State<_UnpackSheet> {
  MpkgPackageInfo? _info;
  String? _inspectError;
  Directory? _destRoot;
  bool _busy = false;
  double _progress = 0;
  String _label = '';
  UnpackResult? _result;
  String? _unpackError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final file = File(widget.record.mpkgPath);
      if (!await file.exists()) {
        if (mounted) setState(() => _inspectError = '原始封包已丢失，无法解包：${widget.record.mpkgPath}');
        return;
      }
      final info = inspectMpkgSync(file, fallbackTitle: widget.record.title);
      final root = await defaultUnpackRoot();
      if (!mounted) return;
      setState(() {
        _info = info;
        _destRoot = root;
      });
    } catch (e) {
      if (mounted) setState(() => _inspectError = _human(e));
    }
  }

  Future<void> _chooseDest() async {
    final current = _destRoot;
    final dir = await getDirectoryPath(initialDirectory: current?.path, confirmButtonText: '解包到这里');
    if (dir == null || !mounted) return;
    setState(() => _destRoot = Directory(dir));
  }

  Future<void> _unpack() async {
    if (_info == null || _destRoot == null || _busy) return;
    setState(() {
      _busy = true;
      _progress = 0;
      _label = '';
      _result = null;
      _unpackError = null;
    });
    try {
      final res = await unpackPackage(
        File(widget.record.mpkgPath),
        _destRoot!,
        folderName: widget.record.title,
        onProgress: (v, label) {
          if (mounted) {
            setState(() {
              _progress = v;
              _label = label;
            });
          }
        },
      );
      await widget.store.markUnpacked(widget.record.id, res.outputDir);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _result = res;
        _progress = 1;
      });
      widget.onMessage('已解包 ${res.fileCount} 个文件到 ${res.outputDir}');
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _unpackError = _human(e);
        });
      }
    }
  }

  Future<void> _openFolder(String dir) async {
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir], mode: ProcessStartMode.detached);
      } else {
        widget.onMessage('输出位置：$dir');
      }
    } catch (e) {
      widget.onMessage('打开文件夹失败：$e');
    }
  }

  Widget _card(AppPalette p, Widget child) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.cardBorder)),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final info = _info;
    final maxH = MediaQuery.of(context).size.height * 0.88;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 14, 22, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Kicker('UNPACK'),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close, size: 20),
                tooltip: '关闭',
                style: IconButton.styleFrom(backgroundColor: p.chipBg, foregroundColor: p.ink),
              ),
            ]),
            const SizedBox(height: 2),
            Text('解包封包', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: -.5)),
            const SizedBox(height: 4),
            Text(widget.record.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.ink)),
            const SizedBox(height: 2),
            Text(widget.record.mpkgPath, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.faint)),
            const SizedBox(height: 10),
            if (_inspectError != null)
              _card(p, Text(_inspectError!, style: TextStyle(color: p.pinkDeep, fontSize: 12.5, height: 1.5)))
            else if (info == null) ...[
              const SizedBox(height: 6),
              Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: p.pink))),
              const SizedBox(height: 10),
            ] else ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                PillTag('${info.entryCount} 个条目'),
                PillTag(formatBytes(info.totalBytes)),
                PillTag(Platform.isAndroid ? 'ANDROID' : 'WINDOWS', dot: p.mint),
              ]),
              const SizedBox(height: 12),
              Text('封包内容（原样写出，不修改）', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.muted)),
              const SizedBox(height: 6),
              Flexible(
                child: Container(
                  decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.cardBorder)),
                  clipBehavior: Clip.antiAlias,
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: info.entries.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: p.barTrack),
                    itemBuilder: (_, i) {
                      final e = info.entries[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(children: [
                          Icon(e.isVideo ? Icons.movie_outlined : (e.isImage ? Icons.image_outlined : Icons.description_outlined), size: 17, color: p.muted),
                          const SizedBox(width: 8),
                          Expanded(child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontSize: 12.5))),
                          const SizedBox(width: 8),
                          Text(formatBytes(e.size), style: TextStyle(color: p.faint, fontSize: 11)),
                        ]),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (_result == null)
                _card(
                  p,
                  Row(children: [
                    Icon(Icons.folder_outlined, size: 18, color: p.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('解包到', style: TextStyle(fontSize: 11, color: p.faint)),
                        Text(_destRoot == null ? '…' : previewOutputPath(_destRoot!.path, widget.record.title),
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.ink)),
                      ]),
                    ),
                    if (Platform.isWindows)
                      TextButton(onPressed: _busy ? null : _chooseDest, child: Text('更换…', style: TextStyle(color: p.pinkDeep, fontWeight: FontWeight.w600))),
                  ]),
                )
              else
                _card(
                  p,
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.check_circle_outline, size: 18, color: p.pinkDeep),
                      const SizedBox(width: 8),
                      Expanded(child: Text('已解包 ${_result!.fileCount} 个文件 · ${formatBytes(_result!.totalBytes)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink))),
                    ]),
                    const SizedBox(height: 4),
                    SelectableText(_result!.outputDir, style: TextStyle(fontSize: 11.5, color: p.muted, height: 1.4)),
                    if (Platform.isWindows) ...[
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: () => _openFolder(_result!.outputDir),
                        icon: const Icon(Icons.folder_open_outlined, size: 17),
                        label: const Text('打开文件夹'),
                        style: TextButton.styleFrom(foregroundColor: p.pinkDeep, padding: EdgeInsets.zero, minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      ),
                    ],
                  ]),
                ),
              if (_busy) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Text(_label.isEmpty ? '正在解包…' : _label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.muted))),
                  const SizedBox(width: 10),
                  Text('${(_progress * 100).clamp(0, 100).toStringAsFixed(0)}%', style: TextStyle(fontSize: 11.5, color: p.muted, fontWeight: FontWeight.w600)),
                ]),
                const SizedBox(height: 6),
                PastelBar(value: _progress, height: 5),
              ],
              if (_unpackError != null) ...[
                const SizedBox(height: 8),
                Text('解包失败：$_unpackError', style: TextStyle(color: p.pinkDeep, fontSize: 12.5, height: 1.4)),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _unpack,
                  icon: Icon(_result == null ? Icons.unarchive_outlined : Icons.refresh_rounded, size: 19),
                  label: Text(_result == null ? '开始解包' : '再解包一份（新文件夹）'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.pinkDeep,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    disabledBackgroundColor: p.pink.withValues(alpha: .4),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// 设置面板：夜间主题、默认输出位置、清空记录（不动文件）。
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.settings, required this.store, required this.onMessage});
  final AppSettings settings;
  final UnpackStore store;
  final void Function(String) onMessage;
  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late final Future<Directory> _rootFuture = defaultUnpackRoot();

  Future<void> _clearRecords() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空解包记录？'),
        content: const Text('只清空列表里的记录，不会删除原始封包，也不会删除已经解包出来的文件。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空记录')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.store.clear();
    if (mounted) Navigator.of(context).pop();
    widget.onMessage('已清空解包记录（文件未改动）');
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 28 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Kicker(p.isNight ? 'NIGHT SETTINGS' : 'UNPACK SETTINGS'),
        const SizedBox(height: 8),
        Text('解包设置', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink, letterSpacing: -.5)),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.settings.nightMode,
          onChanged: (v) async {
            await widget.settings.setNightMode(v);
            if (mounted) setState(() {});
          },
          title: Text('夜间主题（浅蓝 + 浅粉，低亮度）', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: Text('压暗背景和文字亮度，夜里不刺眼', style: TextStyle(color: p.muted, fontSize: 12)),
        ),
        const Divider(height: 22),
        Text('输出位置', style: TextStyle(fontSize: 13, color: p.ink, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        FutureBuilder<Directory>(
          future: _rootFuture,
          builder: (context, snap) => Text(
            snap.hasData
                ? '默认解包到 ${snap.data!.path}\n每个封包新建独立子文件夹；解包出的文件不会被本工具修改或删除。'
                : '每个封包新建独立子文件夹；解包出的文件不会被本工具修改或删除。',
            style: TextStyle(fontSize: 12, color: p.muted, height: 1.5),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          TextButton.icon(
            onPressed: _clearRecords,
            icon: const Icon(Icons.playlist_remove_rounded, size: 18),
            label: const Text('清空解包记录'),
            style: TextButton.styleFrom(foregroundColor: p.pinkDeep, padding: EdgeInsets.zero),
          ),
        ]),
      ]),
    );
  }
}
