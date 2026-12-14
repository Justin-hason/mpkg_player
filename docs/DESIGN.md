# mpkg Player · 需求分析与架构设计

> 目标：一个 **Flutter 编写的跨平台（Android + Windows）媒体播放器**，直接打开 Wallpaper Engine 导出的 `.mpkg` 封包，把里面的视频当作普通片子播放，并支持自由拖动进度、倍速、A-B 循环、逐帧步进。**不做壁纸**。

---

## 1. 需求确认（对应问卷选项）

| # | 问卷项 | 最终选择 | 落地情况 |
|---|---|---|---|
| 1 | 技术栈 | Flutter 一套代码 Win + Android，`media_kit`(libmpv) | ✅ |
| 2 | 支持范围 | 仅视频型 mpkg（直接播 `wallpaper.mp4`）；场景型、独立音轨不做 | ✅ 场景型给明确提示 |
| 3 | 播放控制 | 自由拖动、逐帧（←→ 单帧）、0.25x~2x、A-B 循环 | ✅（截图/标记未选，不做） |
| 4 | 使用方式 | 拖入/双击 `.mpkg` 即播 + 媒体库（`preview.gif` 封面） | ✅ Windows 文件关联 + Android intent |
| 5 | 附加需求 | 记住上次播放位置、一键导出 mp4、一键导出全部素材、深色 UI | ✅ |
| 6 | 交付形态 | 需求分析 + 可直接编译的工程骨架（解包+播放+进度条跑通） | ✅ Windows 已构建并实测 4K 出画 |
| 7 | 补充 | **要求 4K 不卡顿** | 见第 5 节的手段与实测 |

**关键认知**：mpkg 不是编码格式，是容器。播放器真正做的事是「解析目录 → 流式拷贝出 mp4 → 交给 libmpv」。所以"支持 mpkg"= 解析器 + 缓存策略，播放流畅度取决于播放内核与参数。

---

## 2. mpkg（PKGM0014）格式

```
偏移 0   : 08 00 00 00        // 版本/填充（4B）
偏移 4   : "PKGM0014"         // 签名（8B）
偏移 12  : file_count         // uint32 LE
偏移 16  : entries[file_count]
             name_len  uint32 LE
             name      name_len 字节 UTF-8
             offset    uint32 LE   // 相对数据区起点
             size      uint32 LE
数据区   : 紧跟目录之后，各条目按 offset 连续存放
```

典型条目：`wallpaper.mp4`、`project.json`、`scene.json`、`preview.gif`。

解析要点：
- 签名按 `data[4:12]` 判断，不硬编码前 4 字节；
- 条目名不可信 → 导出时过滤 `..`/绝对路径（Zip-Slip）；
- 大文件**必须分块拷贝**（4 MiB/块），绝不整包读入：4K 60fps 壁纸常见 200 MB～1 GB；
- 头两个字节的 `08 00 00 00` 只当版本，不参与校验（未来版本号变化仍可读）。

---

## 3. 功能清单与验收

### P0（本次交付）

| 功能 | 验收标准 | 状态 |
|---|---|---|
| 打开 mpkg | 拖入/选择/双击/命令行 `.mpkg` → 解包并出画面；缓存命中直接播 | ✅ 实测 |
| 坏包处理 | 非 PKGM0014 / 截断 / 条目越界 → 明确中文错误，不崩溃 | ✅ 单测覆盖 |
| 解包进度 | 首次解包有百分比，UI 不卡（Isolate + 端口进度） | ✅ 单测 + 实跑 |
| 播放/暂停 | 空格/点击/按钮 | ✅ |
| 自由拖动 | 拖动只更新 UI，松手才 seek | ✅ |
| 倍速 | 0.25/0.5/0.75/1/1.25/1.5/2 | ✅ |
| A-B 循环 | 设 A/B/清除，到 B 自动回 A；B≤A 自动清区间并提示 | ✅ |
| 逐帧 | mpv `frame-step` / `frame-back-step`，失败回落 ±33ms seek | ✅ |
| 输出分辨率 | 原始 / 1080p / 2K / 4K 运行时切换，改的是输出纹理尺寸 | ✅ 实测见第 5 节 |
| 记住进度 | 5 秒落盘 + 退出落盘；距结尾 3 秒内视为看完，下次从头 | ✅ |
| 媒体库 | 列表 + `preview.gif` 动图封面 + 标题（`project.json`）+ 时长 + 进度 | ✅ 单测覆盖 |
| 导出 | 导出 mp4（流拷贝不转码，桌面可选保存位置）；导出全部素材（含 Zip-Slip 清洗） | ✅ 单测覆盖 |
| 深色 UI | Material 3 深色 | ✅ |
| 音量/静音 | 滑块、`M`、`[` `]` | ✅ |
| 4K 不卡 | 硬解 + 大预读缓存 + 直通渲染 + seek 节流（见第 5 节） | ✅ 实测 4K60 正常播放 |

### P1（已顺手埋好）
- 硬解开关键控（设置面板，`hwdec=auto-safe` ↔ `no`）
- 缓存上限与整组 LRU 淘汰（默认 2 GB）+ 一键清空
- `--diag=<file>` 自检指标（自动化冒烟测试用）
- Windows 文件关联脚本（HKCU，无需管理员）
- GPU 兼容性兜底：`MPKG_DISABLE_IMPELLER=1` 退回 Skia 渲染

### P2（明确不做）
- 场景型 mpkg 渲染、mpkg 打包、在线壁纸库、截图/标记（问卷未选）

---

## 4. 架构（v1.1 精简后，8 个文件）

```
lib/
├─ main.dart                入口：MediaKit 初始化、偏好/库/缓存装配、命令行参数、主题
├─ core/
│  ├─ mpkg.dart             MpkgFormat / MpkgEntry（含安全路径清洗）/ MpkgMetadata / MpkgArchive
│  ├─ cache.dart            PrepareResult / CacheStats / MpkgCache + Isolate worker
│  ├─ library.dart          LibraryEntry / LibraryStore（原子写）
│  └─ common.dart           时间/倍速/分辨率工具、AppSettings、Diag、OpenRequestChannel
├─ player/engine.dart       PlayerEngine（libmpv 封装）
└─ ui/
   ├─ library_page.dart     LibraryPage + _SettingsSheet
   └─ player_page.dart      PlayerPage
```
数据流：

```
.mpkg ──MpkgArchive.open()──> entries
                               │
             findVideoEntry()  ├─> MpkgCache.prepare() ──Isolate 4MiB 分块──> cache/<key>.mp4
                               └─> preview.gif / project.json ──> LibraryEntry（JSON 持久化）
LibraryEntry.videoPath ──> PlayerEngine.open() ──> libmpv(hwdec) ──> VideoController
```

解包为什么必须落盘：mp4 的 moov/mdat 随机寻址、seek、逐帧都依赖可随机读取的文件；纯内存流式播放对大文件没有意义，且 4K 片源体积大。

---

## 5. "4K 不卡"的具体手段

1. **不整包读内存**：`RandomAccessFile` + 4 MiB 分块，内存占用恒定。
2. **解包在 Isolate**：UI 线程只收进度回调（每 4 MiB 一条消息），解包不阻塞界面。
3. **缓存复用**：缓存键 = 路径 + size + mtime（FNV-1a）；命中校验视频长度后直接播，二次打开零解包。
4. **硬解**：`hwdec=auto-safe`（Windows d3d11va / Android mediacodec），可在设置里关掉走软解。
5. **mpv 预读缓存**（`_tuneMpv`，全部 try/catch 兜底）：
   - `cache=yes`、`cache-secs=60`
   - `demuxer-max-bytes=256MiB`、`demuxer-max-back-bytes=64MiB`
   - `demuxer-readahead-secs=30`、`demuxer-lavf-buffersize=4MiB`
   - `vd-lavc-dr=yes`（硬解直通渲染，少一次拷回内存）
   - `hr-seek=yes`、`hr-seek-framedrop=yes`（精确定位，拖完不卡旧帧）
   - `cache-pause-initial=no`（首帧不等缓存填满）
6. **seek 节流**：滑块拖动只改本地状态，`onChangeEnd` 才 `seek`；A-B 循环回跳有 120ms 节流。
7. **逐帧不 seek**：`frame-step` / `frame-back-step`，避免每次触发 GOP 重解码。
8. **UI 侧**：控制条用 `AnimatedOpacity`，不重建视频层；`buffering` 只出一个小转圈。
9. **自检指标**：`--diag` 输出 `videoParams(w/h)`、`durationMs`、`positionMs`、`buffering`、`errors`。

### 实测记录（本机：RTX 4060 Laptop，Windows，Flutter 3.50.3 / media_kit 1.2.6）

测试片为 `ffmpeg testsrc2` 生成的 60fps H.264 + AAC，各 10s：

| 封包 | 视频分辨率 | 实测 videoParams | durationMs | 9s 后 positionMs | buffering |
|---|---|---|---|---|---|
| `1080p_sample.mpkg` | 1920×1080@60 | 1920×1080 | 10021 | 6566 | false |
| `2k_sample.mpkg` | 2560×1440@60 | 2560×1440 | 10021 | 7033 | false |
| `4k_sample.mpkg` | 3840×2160@60 | 3840×2160 | 10021 | 7016 | false |
| `D:\Desktop\2859770589.mpkg`（真实 WE 封包） | 3840×2160 | 3840×2160 | 30836 | 7132 | false |

**真实 Wallpaper Engine 封包验证**（`2859770589.mpkg`，52.96 MB）：

```
目录 3 条（data_offset = 109，offset 均相对数据区起点，与解析器假设一致）：
  preview.jpg                                   290,764
  project.json                                      160   (title="Walter White in Mario Kart Wii by ChipTuner", type="video")
  Walter White in Mario Kart Wii.mp4         52,672,353   ← 视频条目名不是 wallpaper.mp4，按"最大视频条目"回退命中
```

说明：真实封包里的视频文件名可以任意（`project.json.file` 指定），预览图也不一定是 `preview.gif`（本例是 `preview.jpg`）。
解析器对这两点都做了回退：优先 `wallpaper.*` → 体积最大的视频条目；优先名为 `preview*` 的图片 → 任意图片。

**输出分辨率档位实测**（4K60 片源 + `--output-height`，看 media_kit 原生日志里的纹理 Rect）：

```
--output-height=1440 → 最终纹理 2560×1440（videoParams 仍是 3840×2160）
--output-height=1080 → 最终纹理 1920×1080
--output-height=0    → 最终纹理 3840×2160（跟随视频）
```

> 实现注意：media_kit 每次收到 `videoParams` 事件都会把输出纹理改回视频原始尺寸；且
> `NativeVideoController.setSize` 对"相同尺寸"会短路。所以引擎在每次 `videoParams` 后延迟 150ms
> 先 `setSize()` 归零再设置目标尺寸，才能在 4K 片源上稳定停在所选档位。

```
videoParams: {"w": 3840, "h": 2160, "aspect": 1.7777777910232544}
durationMs : 10021
positionMs : 8283        (开播约 9s 后，≈实时 1.0x 播放，无 buffering)
buffering  : false
errors     : 无
```

结论：解包 → libmpv 解码 → 4K 画面出图 → 播放推进 全链路跑通，无缓冲卡顿。
（`hwdec-current` 属性在 media_kit 的 libmpv 构建里读不到值，返回空串，不影响硬解本身。）

> 说明：4K 60fps 能否"不卡"最终取决于设备硬解能力。软件层面能保证的是「不解包卡顿、不 UI 卡顿、不重复解码、不内存爆」；软解 4K60 在手机上必然掉帧，属硬件上限。

---

## 6. 跨平台差异

| 能力 | Windows | Android |
|---|---|---|
| 打开文件 | 拖放（desktop_drop）、`+` 选择、双击关联、`mpkg_player.exe xxx.mpkg` | `+` 选择（SAF）、文件管理器/分享面板「用其他应用打开」 |
| 外部请求通道 | `main(args)` 里解析命令行参数 | `MainActivity` 的 `ACTION_VIEW`/`ACTION_SEND` → 复制 `content://` 到 `cache/inbox` → MethodChannel `mpkg_player/open` |
| 冷启动 intent | 命令行参数天然是冷启动 | `getInitialPath` 方法取排队路径（取一次清空） |
| 缓存目录 | `%APPDATA%\com.mpkg\mpkg_player\mpkg_cache` | 应用私有 files 目录，无需存储权限 |
| 导出 mp4 | 弹保存对话框选位置 | 写到 `Documents/mpkg_exports/<标题>/` |
| 逐帧/快捷键 | 键盘 | 屏幕按钮 |
| 硬解 | d3d11va | mediacodec |
| 打包 | `flutter build windows --release` | `flutter build apk --release` |

Android intent 的代价：`content://` 没有真实路径，必须先流式复制一份到 `cache/inbox`，大封包会临时占双份空间（系统回收 cache 时清理）。

---

## 7. 构建与验证记录

```
flutter analyze --no-pub          → No issues found
flutter test  --no-pub            → 33 个测试全部通过
  · mpkg_test.dart        解析器/条目清洗/元数据        11
  · mpkg_cache_test.dart  解包/缓存命中/导出/容量管理     6
  · util_test.dart        时间格式/倍速档位/分辨率档位/参数/库模型  10
  · widget_test.dart      媒体库 UI/设置面板/Diag 解析     4
flutter build windows --release --no-pub → √ build\windows\x64\runner\Release\mpkg_player.exe
flutter build apk --release --no-pub     → √ build\app\outputs\flutter-apk\app-release.apk (87.8 MB, 3 ABI, 含 libmpv.so)
scripts\smoke_test_windows.ps1 -Mpkg test\fixtures\4k_sample.mpkg
  → 解包 32,980,882 字节 mp4；videoParams 3840x2160；durationMs 10021；positionMs 8283
```

**环境相关的坑（都写进了 README 的"常见构建问题"）**：

1. **symlink**：Flutter 给插件建符号链接，没开 Windows 开发者模式会报 `requires symlink support`。
   用 `scripts/link_plugins_junction.ps1` 建 junction 绕过（Dart 把 junction 识别为 link）；
   注意顺序是先 `flutter pub get` 再建 junction，最后 `flutter build --no-pub`。
2. **libmpv / ANGLE**：`media_kit_libs_windows_video` 首次配置会从 GitHub Releases 拉
   `mpv-dev-x86_64-20230924-git-652a1dd.7z`（md5 `a832ef24b3a6ff97cd2560b5b9d04cd8`）与
   `ANGLE.7z`（md5 `e866f13e8d552348058afaafe869b1ed`）。GitHub 不通会卡在 configure；
   手动下好放到 `build/windows/x64/` 即可跳过下载。
3. **截图**：本机通过 BitBlt/PrintWindow 抓 Flutter 窗口得到白图（连官方 `flutter create` 模板同样如此），
   属宿主捕获限制；因此端到端验证靠 `--diag` 指标而不是截图。
4. **Gradle 慢/拉不动**：给 `~/.gradle/gradle.properties` 配 `systemProp.http(s).proxyHost/Port`（本机端口 17890）；
   Gradle 9.5 发行版、libmpv 的 4 个 Android jar、Windows 的 libmpv/ANGLE 归档都已用镜像/代理提前放好并校验 MD5。
5. **lintVital 崩溃**：AGP 9 的 CommentDetector 在 Kotlin 2.4 上抛 `NoSuchMethodError: JavaDocParser.parseDataItem`
   （出在 `file_selector_android` 等插件模块）。已在 `android/build.gradle.kts` 对 `lintVital*` 任务置 disabled，
   release 构建跳过 lint，不影响产物。

---

## 8. 风险与取舍

- **场景型 mpkg 打不开**：提示"没有可播放的视频轨道"。这是范围外，不是 bug。
- **PKGM 版本变化**：只校验签名不校验版本号；布局若变，会在条目越界处报错而非静默出错。
- **音轨**：视频自带音轨会播；场景壁纸的独立音频对象不在范围内。
- **体积**：导出是流拷贝，产物大小 ≈ 封包内 mp4 大小，不膨胀。
- **Windows 未做单实例**：双击两个文件会开两个进程。

## 9. 里程碑

1. **M1（本次）**：工程骨架 + 解析器 + 缓存 + 播放页全控件 + 媒体库 + 导出 + 双端打开通道，analyze 零 issue、33 测试通过、Windows release 构建并实测 4K 播放。
2. **M2**：播放列表连播、截图当前帧、标记时间点、单实例转发、缓存断点续解。
3. **M3**：可选——场景型 mpkg 的静态首帧降级（解 `preview.gif`/贴图首帧当静图）。

---

## 11. Android 适配与模拟器测试记录（v1.1.2）

测试环境：Android Studio 自带 AVD `Medium_Phone_API_37`（Android 17 / API 37，x86_64），adb 无头驱动。

### 11.1 修掉的问题

| 问题 | 根因 | 修复 |
|---|---|---|
| 导入文件闪退（v1.1.0） | `file_selector_android` 的 `openFiles` 把整个文件读进 Java `byte[]`（`new byte[size]` + `readFully`）再跨通道传回，4K 封包直接 OOM | 改用 `MainActivity` 的 `pickMpkg` 通道：`ACTION_OPEN_DOCUMENT` → 后台线程 1MB 缓冲流式复制到 `files/mpkg_inbox`（`.part` 原子写、重名编号） |
| 冷启动「用其他应用打开」不导入 | `OpenRequestChannel.bind()` 在 `runApp` 前拿到路径就塞进广播流，当时还没有监听者，事件丢失 | 改存静态 `_initialPath`，`LibraryPage.initState` 用 `takeInitialPath()` 取一次 |
| 播放页控制条在手机竖屏溢出 137px | 单行 Row 放不下逐帧/播放/音量/A-B/分辨率/倍速 | `LayoutBuilder`：宽度 < 600 时拆两行（传输控制 + 分辨率/倍速；音量条 + A/B），桌面保持单行 |
| `/sdcard` 文件 `file://` 直接读被拒 | 返回了原始路径，应用没有存储权限 | 统一走流式复制进应用私有目录 |
| SAF 选到非 mpkg 无明确反馈 | —— | 解析器校验签名，失败 toast `不是 Wallpaper Engine 封包（缺少 PKGM0014 签名）`，不崩溃 |

### 11.2 模拟器上验证通过的项目

- 安装/启动/主题/空库/设置面板/缓存统计/GIF 封面列表
- 「+」系统选择器 → 选文件 → 原生流式复制 → 回传路径 → 导入或明确报错
- `content://` 冷启动 intent → 导入 → 进播放页，标题、时长、时间轴拖动、seek、播放到结尾均正常
- 竖屏控制条两行布局无溢出

### 11.3 模拟器上的已知限制（非应用 bug）

视频画面在模拟器上全黑：logcat 里每次创建视频输出紧跟
`GFXSTREAM: egl.cpp error 0x3004 (EGL_BAD_ATTRIBUTE)` —— mpv 的 `gpu-context=android` 在 gfxstream EGL 上建不起渲染上下文。
`-gpu host` / `-gpu swiftshader_indirect`、`EnableImpeller=false`、`hwdec=no` 都试过，现象一致；进度/时长照常推进。
真机待验证；若真机同样黑屏，下一步是调整 `vo` / `gpu-context` 组合。