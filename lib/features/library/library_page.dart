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
import '../../core/platform/open_channel.dart';
import '../../core/settings/app_settings.dart';
import '../../core/util/time_format.dart';
import '../player/player_page.dart';

/// 媒体库：导入/拖放 mpkg、展示封面、进入播放、导出素材。
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.store,
    required this.cache,
    required this.settings,
    this.initialMpkgPath,
  });

  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;
  final String? initialMpkgPath;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _dragging = false;
  bool _busy = false;
  double _progress = 0;
  String _busyLabel = '';
  StreamSubscription<String>? _openSub;

  @override
  void initState() {
    super.initState();
    // Android 热启动 intent：系统把文件丢过来时直接进播放页。
    _openSub = OpenRequestChannel.onOpen.listen((String path) {
      if (!mounted) {
        return;
      }
      unawaited(_importAndPlay(File(path)));
    });
    final String? initial = widget.initialMpkgPath;
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_importAndPlay(File(initial)));
        }
      });
    }
  }

  @override
  void dispose() {
    _openSub?.cancel();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    // Android 的 SAF 不认 mpkg 这种自定义扩展名，只能放开 mime 过滤后自行校验；
    // Windows 走扩展名过滤，体验更好。
    final XTypeGroup group = Platform.isAndroid
        ? const XTypeGroup(label: 'mpkg 封包', mimeTypes: <String>['*/*'])
        : const XTypeGroup(
            label: 'Wallpaper Engine 封包',
            extensions: <String>['mpkg'],
          );
    final List<XFile> files = await openFiles(
      acceptedTypeGroups: <XTypeGroup>[group],
    );
    for (final XFile picked in files) {
      await _import(File(picked.path));
    }
  }

  /// 导入并立即播放（拖入 / 双击 / Android intent）。
  Future<void> _importAndPlay(File file) async {
    final LibraryEntry? entry = await _import(file, autoOpen: true);
    if (entry != null && mounted) {
      await _open(entry);
    }
  }

  Future<LibraryEntry?> _import(File file, {bool autoOpen = false}) async {
    if (!p.basename(file.path).toLowerCase().endsWith('.mpkg')) {
      _toast('只支持 .mpkg 文件：${p.basename(file.path)}');
      return null;
    }
    if (!await file.exists()) {
      _toast('文件不存在：${file.path}');
      return null;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _busyLabel = '解包 ${p.basename(file.path)}';
    });
    try {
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
        id: stableIdFor(
          file.path,
          stat.size,
          stat.modified.millisecondsSinceEpoch,
        ),
        mpkgPath: file.path,
        title: result.title,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
        videoPath: result.videoPath,
        videoBytes: result.videoBytes,
        previewPath: result.previewPath,
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
        lastPlayedAtMs: autoOpen ? 0 : DateTime.now().millisecondsSinceEpoch,
      );
      // 保留已有进度。
      final LibraryEntry? existing = widget.store.byId(entry.id);
      final LibraryEntry saved = await widget.store.upsert(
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
      if (!autoOpen) {
        _toast(
          result.fromCache ? '已缓存，秒开：${result.title}' : '已导入：${result.title}',
        );
      }
      return saved;
    } catch (error) {
      _toast(_humanError(error));
      return null;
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
        onProgress: (double value) {
          if (!mounted) {
            return;
          }
          setState(() => _progress = value);
        },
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
      _toast(_humanError(error));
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
      final String safeTitle = _safeFileName(entry.title);
      String? targetPath;
      if (!all && !Platform.isAndroid) {
        // 桌面端让用户自己挑保存位置（默认文件名 = 标题.mp4）。
        final FileSaveLocation? location = await getSaveLocation(
          suggestedName: '$safeTitle.mp4',
          acceptedTypeGroups: const <XTypeGroup>[
            XTypeGroup(label: 'MP4 视频', extensions: <String>['mp4']),
          ],
        );
        targetPath = location?.path;
        if (targetPath == null) {
          return;
        }
      }
      final Directory documents = await getApplicationDocumentsDirectory();
      final Directory outDir = Directory(
        p.join(documents.path, 'mpkg_exports', safeTitle),
      );
      await outDir.create(recursive: true);
      if (all) {
        final int count = await widget.cache.exportAll(
          entry.mpkgFile,
          outDir,
          onProgress: (double value) {
            if (mounted) {
              setState(() => _progress = value);
            }
          },
        );
        _toast('已导出 $count 个文件到 ${outDir.path}');
      } else {
        final String videoPath = await widget.cache.exportVideo(
          entry.mpkgFile,
          targetPath ?? p.join(outDir.path, '$safeTitle.mp4'),
          onProgress: (double value) {
            if (mounted) {
              setState(() => _progress = value);
            }
          },
        );
        _toast('已导出 ${p.basename(videoPath)}');
      }
    } catch (error) {
      _toast(_humanError(error));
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

  /// 设置面板：硬解开关、默认音量、缓存占用。
  ///
  /// 先弹出面板（立即有内容），缓存占用在面板内部异步加载，
  /// 避免在打开前等待磁盘扫描。
  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF191C1F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext context) => _SettingsSheet(
        cache: widget.cache,
        settings: widget.settings,
        onMessage: _toast,
      ),
    );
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

  String _humanError(Object error) {
    final String text = error.toString();
    return text
        .replaceFirst('MpkgException: ', '')
        .replaceFirst('Exception: ', '');
  }

  String _safeFileName(String value) {
    final String cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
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
            onPressed: () => _showSettings(),
            icon: const Icon(Icons.tune),
            tooltip: '设置',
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
                for (final XFile file in details.files) {
                  final LibraryEntry? entry = await _import(File(file.path));
                  if (entry != null && details.files.length == 1) {
                    await _open(entry);
                  }
                }
              },
              child: Container(
                decoration: _dragging
                    ? BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        ),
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
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (BuildContext context, int index) =>
              _buildTile(entries[index]),
        );
      },
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.movie_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            '拖入 .mpkg 封包，或点右上角 + 导入',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            Platform.isAndroid
                ? '从文件管理器选择 Wallpaper Engine 导出的 .mpkg'
                : '支持直接把多个 .mpkg 拖进窗口；双击关联的 .mpkg 也会直接播放',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(LibraryEntry entry) {
    final bool previewExists =
        entry.previewPath != null && File(entry.previewPath!).existsSync();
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
                  child: previewExists
                      ? Image.file(
                          File(entry.previewPath!),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        )
                      : Container(
                          color: Colors.black26,
                          child: const Icon(
                            Icons.videocam_outlined,
                            color: Colors.white54,
                          ),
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
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${(entry.videoBytes / 1048576).toStringAsFixed(1)} MB'
                      '${entry.durationMs > 0 ? ' · ${formatDuration(Duration(milliseconds: entry.durationMs))}' : ''}'
                      '${entry.lastPositionMs > 3000 ? ' · 已看到 ${formatDuration(Duration(milliseconds: entry.lastPositionMs))}' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (entry.durationMs > 0) ...<Widget>[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: entry.progressFraction,
                        minHeight: 2,
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '更多',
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
                itemBuilder: (BuildContext context) =>
                    const <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(value: 'open', child: Text('播放')),
                      PopupMenuItem<String>(value: 'mp4', child: Text('导出 mp4')),
                      PopupMenuItem<String>(
                        value: 'all',
                        child: Text('导出全部素材'),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem<String>(
                        value: 'remove',
                        child: Text('从库中移除'),
                      ),
                    ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 设置面板内容：硬解开关、默认音量、缓存占用与清理。
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({
    required this.cache,
    required this.settings,
    required this.onMessage,
  });

  final MpkgCache cache;
  final AppSettings settings;
  final void Function(String message) onMessage;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  CacheStats? _stats;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final CacheStats stats = await widget.cache.stats();
    if (mounted) {
      setState(() => _stats = stats);
    }
  }

  Future<void> _cleanup({required bool clearAll}) async {
    final int removed = clearAll
        ? await widget.cache.clear()
        : await widget.cache.enforceLimit();
    if (mounted) {
      Navigator.of(context).pop();
    }
    widget.onMessage(
      clearAll
          ? '已清空缓存（$removed 项）'
          : (removed == 0 ? '未超过上限，无需清理' : '已按最近访问时间清理 $removed 个缓存文件'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CacheStats? stats = _stats;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        28 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '播放设置',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: widget.settings.hardwareDecoding,
            onChanged: (bool value) async {
              await widget.settings.setHardwareDecoding(value);
              if (mounted) {
                setState(() {});
              }
            },
            title: const Text('硬件解码（hwdec=auto-safe）'),
            subtitle: const Text('4K 必开；出现花屏/黑屏时关闭走软解'),
          ),
          Text(
            '默认音量 ${widget.settings.volume.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 13),
          ),
          Slider(
            min: 0,
            max: 100,
            divisions: 20,
            value: widget.settings.volume.clamp(0, 100),
            onChanged: (double value) async {
              await widget.settings.setVolume(value);
              if (mounted) {
                setState(() {});
              }
            },
          ),
          const Divider(height: 24),
          Text(
            stats == null
                ? '正在统计缓存…'
                : '缓存 ${_formatBytes(stats.bytes)} / ${_formatBytes(stats.limitBytes)}'
                      ' · ${stats.packages} 个封包',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: stats?.fraction ?? 0, minHeight: 3),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: () => _cleanup(clearAll: false),
                icon: const Icon(Icons.cleaning_services_outlined),
                label: const Text('按上限清理'),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: () => _cleanup(clearAll: true),
                child: const Text('清空缓存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}
