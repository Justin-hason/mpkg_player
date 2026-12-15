# mpkg Player v1.2.0

「粉绿 Apple 风」美术版：双端界面照着 80 秒发布片重做，README 配上宣传片画面与新 UI 实机截图。功能与 v1.1.2 完全一致，一项没少。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.2.0-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.2.0-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 本版变化

### 双端 UI 按宣传片风格重绘（Flutter 一套主题，Windows / Android 同步）

配色直接取自发布片 `promo/stage/full.css`：
- 浅色（媒体库）：奶油白 `#FBF1F0 / #F9F2F2` → 薄荷 `#E9F0EB/#F5E5EA`
- 深色（播放页）：墨绿 `#0F1613 / #18211D / #26332D`
- 强调：粉 `#F29CB4 / #F3B0C4` → 薄荷绿 `#A8E1CF`（渐变）

细节：
- 媒体库：`● THE PLAYER FOR .MPKG` kicker + 「打开。播放。就这么简单。」大标题 + 拖入/双击/即刻开播/平台 pill 标签；圆角白卡片 + 柔和阴影；粉 → 薄荷渐变进度条；粉色圆形导入按钮；空库卡片、设置面板、弹窗、SnackBar 全部换成粉绿主题；状态栏深色图标；预览图损坏时降级成图标
- 播放页：墨绿径向底 + 半透明圆角控制面板；粉 → 薄荷渐变播放键（粉色光晕）；粉色进度条/音量条；A-B 激活态渐变小胶囊；分辨率/倍速 pill；竖屏两行布局无溢出
- 新增 `lib/ui/style.dart` 设计规范（Kicker / PillTag / PastelBar / 色板 / 渐变）

### README

- 横幅、流程图、吉祥物 SVG 换成粉绿配色；新增 80 秒发布片封面、12 节拍联系表
- 新增「界面也照这套风格重做了」：Android 媒体库 + 播放页实机截图
- 新增与安卓版 Wallpaper Engine 的直白对比（上版）
- 目录/行数更新为 9 个文件、约 2250 行

### 修复（继承自 v1.1.2，未变）

- Android「+」改用系统文档选择器 + 后台流式复制，修复导入大封包 OOM 闪退（file_selector 整文件读入内存）
- 冷启动 intent 路径丢失、竖屏控制条溢出、非 mpkg 明确报错、`file://` 统一流式复制

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：33 个全部通过
- `flutter build apk --release`：成功，`versionName=1.2.0`
- `flutter build windows --release`：成功
- Android 模拟器（Android 17 / API 37）实机跑通新版 UI 并截图（README 里的两张图）
- 已知：模拟器 gfxstream EGL 下视频画面黑屏（有进度无画面），真机视频播放待验证

## 已知限制

- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android 从「打开方式」/ 选择器进入时文件会复制到 `files/mpkg_inbox`，大封包额外占一份空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 文件校验（SHA256）

```
efdf664aca7356d0a8367901da7df21af376cfecaac4c85c046db50963e1b19b  mpkg_player-1.2.0-android-universal.apk
9714f33dfe9e77419b9ad03ff13f003db85c36be5bc95052a78bb63f5a27137b  mpkg_player-1.2.0-windows-x64-portable.zip
ff5e6dc929392bab829685e37e52ae414fb547aa71bbdb55771a15ad8b90287f  mpkg_player.exe
```