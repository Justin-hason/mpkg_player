# mpkg Player v1.0.0

Wallpaper Engine `.mpkg` 封包的播放器（Android + Windows），打开封包即解包出视频并用 libmpv 播放。
不是壁纸引擎：只管**播放**。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.0.0-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.0.0-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 功能

- 拖入 / 双击 / 命令行 `/ 用其他应用打开` `.mpkg` 即播，媒体库带 `preview.gif` / `preview.jpg` 封面
- 自由拖动进度（松手才 seek）、倍速 0.25x~2x、A-B 循环、逐帧（`,` / `.`）
- **输出分辨率 原始 / 1080p / 2K / 4K** 运行时切换（改输出纹理，不是解码分辨率）
- 记住上次播放位置（看完自动从头）、音量 / 静音
- 一键导出 mp4（流拷贝不转码，桌面可选保存位置）、一键导出封包全部素材
- 深色 Material 3 UI；缓存上限 2 GB，按最近访问整组 LRU 淘汰
- 4K 播放：硬解 `hwdec=auto-safe` + mpv 预读缓存 256 MiB + 直通渲染

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：31 个测试全部通过（解析器 / 缓存 / 导出 / LRU / 分辨率档位 / 参数解析 / 组件）
- 实测 1080p / 2K / 4K（60fps H.264）和真实 WE 封包（3840×2160，30.8s）均正常播放，无 buffering
- 输出分辨率实测：4K 片源设 2K → 纹理 2560×1440；设 1080p → 1920×1080；原始 → 3840×2160

## 使用

1. 在 Wallpaper Engine 里导出壁纸，得到 `.mpkg`（预渲染视频型）
2. Windows：解压 zip → 运行 `mpkg_player.exe` → 把 `.mpkg` 拖进窗口；或双击关联文件（可选执行 `scripts/associate_mpkg.ps1`）
3. Android：安装 APK → 右上角 `+` 选 `.mpkg`，或在文件管理器里「用其他应用打开」
4. 首次打开会解包（有百分比），之后走缓存秒开

## 已知限制

- 只支持视频型 mpkg（含 `wallpaper.mp4` 或任意视频条目）；**场景型**（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力；软解 4K60 在手机上必然掉帧
- Android 从「打开方式」进入时文件会复制到 `cache/inbox`（content:// 无真实路径），大封包额外占一份临时空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 构建

```bash
flutter pub get
flutter build windows --release   # build\windows\x64\runner\Release\mpkg_player.exe
flutter build apk --release       # build\app\outputs\flutter-apk\app-release.apk
```

详细的需求分析、架构、4K 方案、构建踩坑（symlink / libmpv 下载 / lintVital）见仓库
`docs/DESIGN.md` 与 `README.md`。

## 文件校验（SHA256）

```
4d2471720afd65a10bfe67e7ad1a4d05017707ca87f569b6c0997f6a4e886b3f  mpkg_player-1.0.0-android-universal.apk
0f01b635ff94c713c113eb24012a226bd56bb9f6c47a69ef5a83222b77a547cd  mpkg_player-1.0.0-windows-x64-portable.zip
daa923a73ebc196ca6d2e68a790de686eb658a8428d72bd3202a99ec6e574a07  mpkg_player.exe
```
