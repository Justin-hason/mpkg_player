import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/library/library_entry.dart';
import '../../core/library/library_store.dart';
import '../../core/mpkg/mpkg_cache.dart';
import '../../core/settings/app_settings.dart';
import '../player/player_engine.dart';
import '../player/player_page.dart';

/// 媒体库：导入/拖放 mpkg、展示封面、进入播放、导出素材。
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.store,
    required this.cache,
    required this.settings,
  });

  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _dragging = false;
  bool _busy = false;
  double _progress = 0;
  String _busyLabel = '';

  Future<void> _pickFiles() async {
    // Android 的 SAF 不认 mpkg 这种自定义扩展名，只能放开 mime 过滤后自行校验；
    // Windows 走扩展名过滤，体验更好。
    final XTypeGroup group = Platform.isAndroid
        ? const XTypeGroup(label: 'mpkg 封包', mimeTypes: <String>['*/*'])
        : const XTypeGroup(label: 'Wallpaper Engine 封包', extensions: <String>['mpkg']);
    final List<XFile> files = await openFiles(acceptedTypeGroups: <XTypeGroup>[group]);
    for (final XFile picked in files) {
      await _import(File(picked.path));
    }
  }

  Future<void> _import(File file) async {
    if (!p.basename(file.path).toLowerCase().endsWith('.mpkg')) {
      _toast('只支持 .mpkg 文件：${p.basename(file.path)}');
      return;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _busyLabel = '解包 ${p.basename(file.path)}';
    });
    try {
      await widget.cache.enforceLimit();
      final PrepareResult result = await widget.cache.prepare(
        file,
        onProgress: (double value) {
          if (!mounted) {
            return;
          }
          setState(() => _progress = value);
        },
      );
      final FileStat stat = await file.stat();
      final LibraryEntry entry = LibraryEntry(
        id: stableIdFor(file.path, stat.size, stat.modified.millisecondsSinceEpoch),
        mpkgPath: file.path,
        title: result.title,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
        videoPath: result.videoPath,
        videoBytes: result.videoBytes,
        previewPath: result.previewPath,
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
        lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      // 保留已有进度。
      final LibraryEntry? existing = widget.store.byId(entry.id);
      await widget.store.upsert(
        existing == null
            ? entry
            : entry.copyWith(
                lastPositionMs: existing.lastPositionMs,
                durationMs: existing.durationMs,
              ),
      );
      if (mounted) {
        setState(() => _progress = 1);
      }
    } catch (error) {
      _toast(error.toString().replaceFirst('MpkgException: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = 0;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _open(LibraryEntry entry) async {
    setState(() {
      _busy = true;
      _progress = 0;
      _busyLabel = '准备 ${entry.title}';
    });
    try {
      final PrepareResult result = await widget.cache.prepare(
        entry.mpkgFile,
        onProgress: (double value) => setState(() => _progress = value),
      );
      if (!mounted) {
        return;
      }
      final LibraryEntry refreshed = entry.copyWith(
        videoPath: result.videoPath,
        videoBytes: result.videoBytes,
        previewPath: result.previewPath,
      );
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(
            entry: refreshed,
            store: widget.store,
            settings: widget.settings,
          ),
        ),
      );
    } catch (error) {
      _toast(error.toString().replaceFirst('MpkgException: ', ''));
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _export(LibraryEntry entry, {required bool all}) async {
    setState(() {
      _busy = true;
      _progress = 0;
      _busyLabel = all ? '导出全部素材' : '导出 mp4';
    });
    try {
      final Directory documents = await getApplicationDocumentsDirectory();
      final Directory outDir = Directory(
        p.join(documents.path, 'mpkg_exports', _safeFileName(entry.title)),
      );
      await outDir.create(recursive: true);
      if (all) {
        final int count = await widget.cache.exportAll(
          entry.mpkgFile,
          outDir,
          onProgress: (double value) => setState(() => _progress = value),
        );
        _toast('已导出 $count 个文件到 ${outDir.path}');
      } else {
        final String videoPath = await widget.cache.exportVideo(
          entry.mpkgFile,
          p.join(outDir.path, '${_safeFileName(entry.title)}.mp4'),
          onProgress: (double value) => setState(() => _progress = value),
        );
        _toast('已导出 ${p.basename(videoPath)} 到 ${outDir.path}');
      }
    } catch (error) {
      _toast(error.toString().replaceFirst('MpkgException: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = 0;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _remove(LibraryEntry entry) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('从媒体库移除？'),
        content: Text('只移除记录与缓存，不会删除原始文件：\n${entry.mpkgPath}'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await widget.store.remove(entry.id);
    final File cached = File(entry.videoPath);
    if (await cached.exists()) {
      try {
        await cached.delete();
      } catch (_) {
        // 缓存删不掉不影响库记录。
      }
    }
  }

  void _toast(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  String _safeFileName(String value) {
    final String cleaned = value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'mpkg_export' : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('mpkg Player'),
        actions: <Widget>[
          IconButton(
            onPressed: _busy ? null : _pickFiles,
            icon: const Icon(Icons.add),
            tooltip: '导入 mpkg',
          ),
          IconButton(
            onPressed: () async {
              final int removed = await widget.cache.enforceLimit();
              _toast(removed == 0 ? '缓存未超过上限，无需清理' : '已清理 $removed 个缓存文件');
            },
            icon: const Icon(Icons.cleaning_services_outlined),
            tooltip: '清理缓存',
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_busy) _buildBusyBar(),
          Expanded(
            child: DropTarget(
              onDragEntered: (_) => setState(() => _dragging = true),
              onDragExited: (_) => setState(() => _dragging = false),
              onDragDone: (DropDoneDetails details) async {
                setState(() => _dragging = false);
                for (final file in details.files) {
                  await _import(File(file.path));
                }
              },
              child: Container(
                decoration: _dragging
                    ? BoxDecoration(
                        border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
                      )
                    : null,
                child: _buildBody(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBusyBar() {
    return Column(
      children: <Widget>[
        LinearProgressIndicator(
          value: _progress > 0 && _progress < 1 ? _progress : null,
          minHeight: 3,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _busyLabel,
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              Text(
                '${(_progress * 100).clamp(0, 100).toStringAsFixed(0)}%',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody() {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (BuildContext context, _) {
        final List<LibraryEntry> entries = widget.store.entries;
        if (entries.isEmpty) {
          return _buildEmpty();
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          itemCount: entries.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (BuildContext context, int index) => _buildTile(entries[index]),
        );
      },
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.movie_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text('拖入 .mpkg 封包，或点右上角 + 导入', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            Platform.isAndroid ? '从文件管理器选择 Wallpaper Engine 导出的 .mpkg' : '支持直接把多个 .mpkg 拖进窗口',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(LibraryEntry entry) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy ? null : () => _open(entry),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 96,
                  height: 54,
                  child: (entry.previewPath != null && File(entry.previewPath!).existsSync())
                      ? Image.file(File(entry.previewPath!), fit: BoxFit.cover, gaplessPlayback: true)
                      : Container(
                          color: Colors.black26,
                          child: const Icon(Icons.videocam_outlined, color: Colors.white54),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${(entry.videoBytes / 1048576).toStringAsFixed(1)} MB'
                      '${entry.durationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: entry.durationMs))}' : ''}'
                      '${entry.lastPositionMs > 3000 ? ' · 已看到 ${formatDuration(Duration(milliseconds: entry.lastPositionMs))}' : ''}',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    if (entry.durationMs > 0) ...<Widget>[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: entry.progressFraction, minHeight: 2),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (String value) {
                  switch (value) {
                    case 'open':
                      _open(entry);
                    case 'mp4':
                      _export(entry, all: false);
                    case 'all':
                      _export(entry, all: true);
                    case 'remove':
                      _remove(entry);
                  }
                },
                itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'open', child: Text('播放')),
                  PopupMenuItem<String>(value: 'mp4', child: Text('导出 mp4')),
                  PopupMenuItem<String>(value: 'all', child: Text('导出全部素材')),
                  PopupMenuDivider(),
                  PopupMenuItem<String>(value: 'remove', child: Text('从库中移除')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
