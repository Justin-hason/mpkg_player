# mpkg Player

> Wallpaper Engine `.mpkg` 封包的 **播放器**（不是壁纸引擎）。Android + Windows，一套 Flutter 代码。
> 打开封包 → 解出里面的 `wallpaper.mp4` → 用 libmpv 播放，支持自由拖进度、倍速、A-B 循环、逐帧。

![status](https://img.shields.io/badge/flutter-3.50-02569B)
![platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows-3DDC97)
![player](https://img.shields.io/badge/engine-media__kit%20(libmpv)-orange)

---

## 这是什么

Wallpaper Engine 导出的 `.mpkg` **不是视频格式**，而是自定义容器（签名 `PKGM0014`）：

```
offset 0   : 08 00 00 00            // 版本/填充
offset 4   : "PKGM0014"             // 签名
offset 12  : file_count  uint32 LE
entries    : name_len uint32 | name | offset uint32 | size uint32
data       : 紧跟目录，按 offset 连续存放
```

典型条目：`wallpaper.mp4`、`project.json`、`scene.json`、`preview.gif`。

所以"播放 mpkg"= 解析目录 + 分块取出 mp4 + 交给播放内核。本项目把这条链路做完整：

- **不解包到内存**：`RandomAccessFile` + 4 MiB 分块，内存占用恒定，1 GB 封包也不会 OOM；
- **解包在 Isolate**：UI 线程只收进度，4K 大文件解包时界面不掉帧；
- **缓存复用**：缓存键 = 路径 + 大小 + 修改时间，二次打开直接播；
- **libmpv 硬解**：`hwdec=auto-safe`（Windows → d3d11va，Android → mediacodec）。

## 功能

| 功能 | 状态 |
|---|---|
| 拖入 / 选择 `.mpkg` 即播 | ✅ |
| 媒体库（`preview.gif` 动图封面、标题、大小、进度） | ✅ |
| 自由拖动进度（拖动只更新 UI，松手才 seek） | ✅ |
| 倍速 0.25x ~ 2x | ✅ |
| A-B 循环 | ✅ |
| 逐帧（mpv `frame-step` / `frame-back-step`） | ✅ |
| 记住上次播放位置 | ✅ |
| 导出 mp4（流拷贝，不转码） | ✅ |
| 导出封包全部素材 | ✅ |
| 深色 Material 3 UI | ✅ |
| 场景型 mpkg（`scene.json` + 贴图） | ❌ 明确不支持，会提示"没有可播放的视频轨道" |

## 快捷键（桌面端）

| 键 | 动作 |
|---|---|
| `空格` | 播放 / 暂停 |
| `←` / `→` | 后退 / 前进 5 秒 |
| `Shift + ←/→` | 后退 / 前进 30 秒 |
| `,` / `.` | 上一帧 / 下一帧 |
| `A` / `B` | 记 A 点 / B 点 |
| `C` | 清除 A-B 区间 |

## 技术栈

- **Flutter 3.50 / Dart 3.14**，Material 3（`package:material_ui`，`flutter/material.dart` 自 3.47 起已废弃）
- **media_kit 1.2 + libmpv**：双端统一播放内核，硬解可控
- `desktop_drop` 拖放、`file_selector` 选文件、`path_provider` 路径、`shared_preferences` 偏好

## 目录

```
lib/
├─ main.dart                    MediaKit 初始化 + 依赖装配
├─ app.dart                     深色主题 / 路由
├─ core/
│  ├─ mpkg/                     格式常量、目录解析、元数据、缓存（Isolate）
│  ├─ library/                  媒体库模型与 JSON 持久化
│  └─ settings/                 倍速/音量/硬解偏好
└─ features/
   ├─ library/                  媒体库页（拖放、导入、导出）
   └─ player/                   播放页 + 播放内核封装
docs/DESIGN.md                  需求分析、架构、4K 性能方案、跨平台差异
```

## 构建

### 依赖

- Flutter 3.50+（含 Dart 3.14+）
- **Windows**：Visual Studio 2022 + "Desktop development with C++" 工作负载
- **Android**：Android SDK（compileSdk 35+）+ JDK 17

```bash
flutter pub get
```

### Windows

```bash
flutter build windows --release
# 产物：build\windows\x64\runner\Release\mpkg_player.exe
```

### Android

```bash
flutter build apk --release
# 产物：build\app\outputs\flutter-apk\app-release.apk
```

> 首次构建会拉取 media_kit 的 libmpv 预编译库（约 20–40 MB），需联网。

### 开发运行

```bash
flutter run -d windows     # 或 -d <android-device-id>
```

## 使用

1. 在 Wallpaper Engine 里右键壁纸 → **发送至移动设备 / 导出** → 选择预渲染，得到 `.mpkg`；
2. Windows：把 `.mpkg` 直接拖进窗口；Android：点右上角 `+` 选择文件；
3. 首次打开会解包（有百分比进度），之后走缓存秒开；
4. 拖动时间轴挑片段，`A`/`B` 圈区间循环，`,`/`.` 逐帧看细节；
5. 需要原始文件时：条目菜单 → **导出 mp4** 或 **导出全部素材**。

## 已知限制

- **只支持视频型 mpkg**。场景型（`scene.json` + 贴图 + 着色器）需要完整的 WE 场景渲染器，不在本项目范围。
- 4K 60fps 是否顺畅取决于设备硬解能力；软解 4K60 在手机上必然掉帧，这是硬件上限，不是播放器问题。
- Android 端暂未注册"用其他应用打开 .mpkg"的 intent-filter（路线图 M2）。

## 路线图

- [ ] M2：文件关联 / "打开方式"、播放列表连播、截图当前帧、缓存 LRU 上限
- [ ] M3：场景型 mpkg 的静态首帧降级（只取 `preview.gif` / 首帧贴图当静图播）

## License

MIT
