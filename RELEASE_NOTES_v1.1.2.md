# mpkg Player v1.1.2

这一版是 Android 实测后的修复版：模拟器上跑通了导入/打开/控制条，又修掉两个真实问题。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.1.2-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.1.2-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 相对 v1.1.1 的修复

1. **冷启动 intent 丢失**：`OpenRequestChannel.bind()` 在 `runApp` 前就把 `getInitialPath` 的结果塞进广播流，当时还没有监听者，路径被丢掉 →「用其他应用打开」后媒体库仍是空的。改为静态 `_initialPath` + `takeInitialPath()`，页面挂载时取一次。已在模拟器用 `content://` 冷启动 intent 验证通过。
2. **播放页控制条在手机竖屏溢出 137px**（黄黑斜纹 `RenderFlex overflowed`）：单行放下逐帧/播放/音量/A-B/分辨率/倍速。改为 `LayoutBuilder`，窄屏拆两行，桌面保持单行。模拟器竖屏验证无溢出。
3. 导入非 mpkg 文件明确提示 `不是 Wallpaper Engine 封包（缺少 PKGM0014 签名）`，进程不崩。
4. `.mpkg` 统一流式复制进 `files/mpkg_inbox`（含 `file://` 的情况），`/sdcard` 不可读时不再报 permission denied。

（v1.1.1 已修：Android「+」不再用 `file_selector.openFiles` —— 它把整个文件读进 `byte[]`，几百 MB 的封包直接 OOM 闪退；改为 `ACTION_OPEN_DOCUMENT` + 后台线程 1MB 缓冲流式复制，`.part` 原子写，重名自动编号。）

## 模拟器上验证通过

环境：`Medium_Phone_API_37`（Android 17 / API 37，x86_64），adb 无头驱动。

- 安装 / 启动 / 深色 UI / 空库提示 / 设置面板 / 缓存统计 / GIF 封面列表
- 「+」系统文件选择器 → 原生流式复制 → 回传路径 → 导入成功或明确报错（无闪退）
- `content://` 冷启动「用其他应用打开」→ 导入 → 自动进入播放页；标题、时长、时间轴拖动、seek、播放到结尾正常
- 竖屏控制条两行布局无溢出

## 已知限制

- **模拟器黑屏**：部分 Android 模拟器（gfxstream）上 mpv 的 `gpu-context=android` 创建 EGL 上下文失败（logcat：`GFXSTREAM ... EGL_BAD_ATTRIBUTE`），进度/时长正常但没画面。试过 `-gpu host`、`swiftshader_indirect`、关 Impeller、关硬解均无效，属模拟器侧限制；真机待验证
- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android 从「打开方式」/ 选择器进入时文件会复制到 `files/mpkg_inbox`，大封包额外占一份空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：33 个全部通过
- Windows release 重建成功
- Android release APK：`versionName=1.1.2`、`versionCode=4`

## 文件校验（SHA256）

```
7f40ee4517763e7ae19d8a8d29a8c6c501a48b03113eb82ae80126f4c23fe3cc  mpkg_player-1.1.2-android-universal.apk
05d9a1770b0db6db289daf3407a2640321cdbd12e0e9b515da887e780a52c572  mpkg_player-1.1.2-windows-x64-portable.zip
aba9d2bc4a8b5849322f507a8ee39328ac977c5ba6e453d7783bcfed057e4f6c  mpkg_player.exe
```