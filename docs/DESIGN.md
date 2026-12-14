# mpkg Player · 需求分析与架构设计

> 目标：一个 **Flutter 编写的跨平台（Android + Windows）媒体播放器**，直接打开 Wallpaper Engine 导出的 `.mpkg` 封包，把里面的视频当作普通片子播放，并支持自由拖动进度、倍速、A-B 循环、逐帧步进。**不做壁纸**。

---

## 1. 结论先行：需求边界

| 项 | 决策 | 理由 |
|---|---|---|
| 封包类型 | 只支持 **视频型 mpkg**（内含 `wallpaper.mp4`/`webm`/`mov`） | 你确认的范围；场景型（`scene.json`+贴图）需要整套 WE 场景渲染器，工作量是另一个量级 |
| 播放内核 | **media_kit（libmpv）双端统一** | 你选的 `video_player + media_kit` 里，`video_player` 在 Windows 不可用、Android 上倍速/逐帧/精确定位能力弱；统一走 libmpv 才能一套代码两端行为一致，且 `hwdec` 可控 |
| 使用方式 | 拖入即播 + 媒体库 | Windows 用系统拖放，Android 用文件选择器（系统无桌面拖放） |
| 数据处理 | **解包 → 落盘缓存 mp4 → 播放** | mp4 播放需要可随机寻址的文件；mp4 在多处被 moov/mdat 交错，纯内存流式播放没意义，且 4K 体积大 |
| 不做 | 场景壁纸渲染、DRM、在线下载、壁纸应用 | 与"播放器"目标无关 |

**关键认知**：mpkg 不是编码格式，是容器。播放器真正做的事是「解析目录 → 流式拷贝出 mp4 → 交给 libmpv」。所以"支持 mpkg"= 解析器 + 缓存策略，播放质量完全取决于播放内核。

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

解析要点（已在你现有 `mpkg_tool.py` 验证过）：
- 签名按 `data[4:12]` 判断，不要硬编码前 4 字节；
- 条目名不可信 → 输出时必须过滤 `..`/绝对路径（Zip-Slip）；
- 大文件**必须分块拷贝**（4 MiB/块），绝不 `readAsBytes` 整个封包：4K 60fps 壁纸常见 200 MB～1 GB，一次性读入在手机上直接 OOM。

---

## 3. 功能清单与验收标准

### P0（骨架必做，本次交付）
| 功能 | 验收标准 |
|---|---|
| 打开 mpkg | 拖入/选择 `.mpkg` → ≤2s 内出画面（缓存命中时 ≤300ms） |
| 坏包处理 | 非 PKGM0014 / 截断 / 条目越界 → 明确错误提示，不崩溃 |
| 解包进度 | 首次解包有百分比进度（文件越大越明显），UI 不卡死 |
| 播放/暂停 | 空格键（桌面）与按钮均可 |
| 自由拖动 | 拖动时间轴时**只更新 UI**，松手才 seek；4K 上不出现连续解码风暴 |
| 倍速 | 0.25/0.5/0.75/1/1.25/1.5/2，切换即时生效 |
| A-B 循环 | 设 A、设 B、清除；播放到 B 自动回 A |
| 逐帧 | ←/→ 单帧前后（mpv `frame-step`，不重新解码整段） |
| 记住进度 | 退出/暂停后重开回到上次位置（距结尾 <3s 时从头开始） |
| 媒体库 | 列表 + `preview.gif` 动图封面 + 标题（读 `project.json`）+ 时长 |
| 导出 | 一键导出 mp4（流拷贝，不转码）；一键导出全部素材到目录 |
| 深色 UI | Material 3 深色，无白闪 |

### P1（骨架留接口）
- 播放列表/连播、截图当前帧、标记时间点
- 硬件解码开关（部分老 GPU 上 `hwdec` 会花屏，需要 fallback）
- 缓存容量上限与 LRU 清理（默认 2 GB）

### P2（明确不做）
- 场景型 mpkg 渲染、mpkg 打包、在线壁纸库

---

## 4. 架构

```
lib/
├─ main.dart                    MediaKit.ensureInitialized + 深色主题
├─ app.dart                     MaterialApp / 路由
├─ core/
│  ├─ mpkg/
│  │  ├─ mpkg_format.dart       常量、MpkgEntry、MpkgException
│  │  ├─ mpkg_reader.dart       随机读取解析目录 + 分块 extractEntry
│  │  ├─ mpkg_metadata.dart     解析 project.json（title/type/preview）
│  │  └─ mpkg_cache.dart        解包落盘、缓存复用、LRU 清理（Isolate 内执行）
│  ├─ library/
│  │  ├─ library_entry.dart     库条目模型（含 lastPositionMs）
│  │  └─ library_store.dart     JSON 持久化（应用支持目录）
│  └─ settings/app_settings.dart 倍速/音量/hwdec 等偏好
├─ features/
│  ├─ library/library_page.dart 媒体库 + 导入 + 拖放热区
│  └─ player/
│     ├─ player_page.dart       UI + 交互 + 快捷键
│     └─ player_controller.dart 播放内核封装（seek/rate/AB/frame-step）
└─ widgets/                     时间轴、控制条、空态
```

数据流：
```
.mpkg ──MpkgReader.parse()──> entries
                              │
              findVideoEntry()├──> MpkgCache.prepare() ──Isolate 分块拷贝──> cache/xxx.mp4
                              └──> preview.gif / project.json ──> LibraryEntry
LibraryEntry ──> media_kit Player.open(cache/xxx.mp4)
```

---

## 5. "4K 不卡"的具体手段（这是本需求的真正难点）

1. **禁止整包读入内存**：`RandomAccessFile` + 4 MiB 分块，内存占用恒定 ~8 MB。
2. **解包放 Isolate**：Dart UI 线程只收进度回调，避免掉帧；解包与播放互不阻塞。
3. **缓存复用**：缓存键 = `文件名 + size + mtime`，命中时校验文件长度后直接播；二次打开零解包。
4. **硬解**：`VideoControllerConfiguration(enableHardwareAcceleration: true)`，mpv `hwdec=auto-safe`
   - Windows → `d3d11va` / `dxva2`
   - Android → `mediacodec`（4K60 需设备支持 HEVC/H.264 硬解；软解 4K60 在手机上必卡，属硬件上限）
5. **seek 节流**：`Slider.onChanged` 只更新本地状态，`onChangeEnd` 才 `player.seek()`；拖动中不触发解码。
6. **逐帧不 seek**：用 mpv `frame-step` / `frame-back-step`，避免每次 seek 触发 GOP 重解码。
7. **缓存参数**：`--cache=yes --demuxer-max-bytes=64MiB --demuxer-readahead-secs=20`，减少 4K 大码率下的抖动。
8. **UI 侧**：`Video` widget 关闭多余的 filter/圆角；控制条淡出用 `AnimatedOpacity`，不重建视频层。
9. **别在高刷屏上锁 30fps 渲染**：让 mpv 自己 vsync；Flutter 侧只负责控件。

> 说明：4K 60fps 能否"不卡"最终取决于设备硬解能力。软件层面能保证的是「不解包卡顿、不 UI 卡顿、不重复解码、不内存爆」。

---

## 6. 跨平台差异

| 能力 | Windows | Android |
|---|---|---|
| 拖入文件 | `desktop_drop`，整窗热区 | 无桌面拖放 → 文件选择器 + 后续可加「打开方式」intent |
| 文件关联 | 需改 `windows/runner` + 安装器写注册表（骨架先不做，README 给步骤） | manifest `VIEW/SEND` intent-filter（P1） |
| 缓存目录 | `%LOCALAPPDATA%`（path_provider `getApplicationSupportDirectory`） | 应用私有 `files/cache`，无需存储权限 |
| 逐帧快捷键 | 键盘 ←/→、空格、A/B | 屏幕按钮 |
| 硬解 | d3d11va | mediacodec |
| 打包 | `flutter build windows`（需 VS2022 + C++ 桌面负载） | `flutter build apk --release`（需 Android SDK + JDK17） |

---

## 7. 风险与取舍

- **场景型 mpkg 打不开**：会提示"该封包不含视频轨道（场景壁纸）"。这是范围外，不是 bug。
- **PKGM 版本变化**：只校验签名不校验版本号，未来版本若改布局会在条目越界处报错而非静默出错。
- **音量/音轨**：mpkg 的视频通常自带音轨；场景壁纸的独立音频对象不在范围内。
- **导出体积**：导出是流拷贝，产物大小 ≈ 封包内 mp4 大小，不额外膨胀。

---

## 8. 里程碑

1. **M1（本次）**：工程骨架 + 解析器 + 缓存 + 播放页全控件 + 媒体库 + 导出，`flutter analyze` 零 error。
2. **M2**：文件关联/打开方式、播放列表、截图、缓存上限 LRU。
3. **M3**：可选——场景型 mpkg 的静态首帧降级（只解 `preview.gif`/贴图首帧当静图播）。
