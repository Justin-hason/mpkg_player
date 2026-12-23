<div align="center">

<img src="docs/assets/icon.png" alt="mpkg Unpacker" width="104"/>

# mpkg Unpacker

**只做一件事：把 `.mpkg` 解包出来。**

![platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows-3DDC97)
![flutter](https://img.shields.io/badge/flutter-3.50-02569B)
![tests](https://img.shields.io/badge/tests-passing-brightgreen)

</div>

---

## 这是什么

`mpkg Unpacker` 是从 [mpkg Player](../) v1.3.1 分出来的**基础解包工具分支**：

- **只解包**：把 `.mpkg`（Wallpaper Engine PKGM0014 容器）里的全部条目解出来；
- **原样落盘**：条目按封包里的原始字节分块写出，不播放、不转码、不解析视频；
- **产生的主文件不进行操作**：写出之后本工具不会再读取、改名、移动或删除解出来的文件；不建缓存、不记播放进度；
- **不覆盖已有文件**：每次解包都在输出根目录下**新建独立子文件夹**（`标题`、`标题 (2)`…）；中途失败只清理本次新建的文件夹；
- **UI 复刻当前版本**：沿用 mpkg Player 的粉绿 Apple 风界面（浅色媒体库 → 解包记录）、粉→薄荷渐变进度条、圆角卡片、pill 标签，以及浅蓝 + 浅粉低亮度夜间主题。

相比播放器版本移除了：media_kit / libmpv 播放内核、2GB 解包缓存、播放进度、播放页、相册导出。安装包更小，也不再把视频解到缓存里。

## 下载（v0.1.0）

- Windows 免安装包：`mpkg_unpacker-0.1.0-windows-x64-portable.zip`（解压后运行 `mpkg_unpacker.exe`）
- Windows 单文件：`mpkg_unpacker.exe`（运行时需与压缩包内其它文件同目录）
- Android 通用 APK：`mpkg_unpacker-0.1.0-android-universal.apk`（arm64-v8a / armeabi-v7a / x86_64，Android 7.0 及以上）

## 界面

<p align="center">
<img src="docs/assets/ui-unpacker-home.jpg" alt="mpkg Unpacker 主页面" width="40%"/>
&nbsp;&nbsp;
<img src="docs/assets/ui-unpacker-sheet.jpg" alt="解包面板与解包结果" width="40%"/>
</p>

- 主页面：`THE UNPACKER FOR .MPKG` kicker +「打开。解包。」大标题 + 拖入 / 双击 / 原样解包标签，下面是解包记录卡片（标题、体积、条目数、待解包 / 已解包）
- 点卡片（或拖入 / 打开单个封包）→ 解包面板：封包内容清单（条目名 + 大小）、输出位置、`开始解包` 进度、完成后显示输出目录与「打开文件夹」（Windows）
- 设置面板：夜间主题、默认输出位置说明、清空解包记录（只清记录，不动文件）
- 右上角：月亮/太阳（日间粉绿 / 夜间浅蓝浅粉一键切换，记住选择）、`+` 导入、设置

## 使用

### Windows

1. 解压 release 压缩包，运行 `mpkg_unpacker.exe`（整目录一起移动，不要只拷 exe）。
2. 把 `.mpkg` 拖进窗口、拖到 exe 上，或点右上角 `+` 选择；封包只被读取，不会被改动。
3. 在解包面板点 `开始解包`：默认输出到 `文档\mpkg_unpacked\<标题>\`，可点「更换…」选择别的根目录；完成后可点「打开文件夹」。
4. 同一个封包再解一次会新建 `标题 (2)`，不会覆盖之前解出的文件。
5. 单实例：程序已在运行时，再打开另一个 `.mpkg` 会交给已有窗口并置前。
6. 可选：在程序目录运行 `scripts\associate_mpkg.ps1` 注册 `.mpkg` 双击关联（只写当前用户注册表）。

### Android

1. 安装 APK（通用包：arm64-v8a / armeabi-v7a / x86_64）。
2. 点右上角 `+` 选择 `.mpkg`，或在文件管理器里用 mpkg Unpacker 打开（带 `.mpkg` 的 `file://` / `content://` / 分享）。
3. 解包面板点 `开始解包`：输出到应用专属 Downloads 的 `mpkg_unpacked/<标题>/`（`Android/data/com.mpkg.mpkg_unpacker/files/Download/mpkg_unpacked/`，文件管理器 / 电脑可见）。
4. 通过「用其他应用打开」进入时，封包会先流式复制一份到应用私有目录 `files/mpkg_inbox`；在记录上「从记录移除」会删掉这份副本（不动你的原始文件和解包结果）。

## 解包规则与安全性

- 只接受 PKGM0014 签名的封包；文件过小、目录截断、条目越界会明确报错；
- 不依赖视频编码：H.264 / HEVC / AV1、4K、超过 2GB 的超大视频都按原始字节写出（不缓存、无 2GB 限制）；
- 8 MiB 分块流式拷贝，内存占用恒定；解包在 Isolate 中运行，界面不卡、进度实时更新；
- 封包内路径先清洗：去掉 `..`、盘符、非法字符、Windows 保留名与尾点，并校验最终路径仍在本次输出目录内；
- 封包内同名 / 仅大小写不同的条目会自动改成 `名字 (2).ext`，两个都保留，绝不互相覆盖；
- 解包出的文件不会被本工具二次处理；「清空解包记录」只删列表记录。

## 与原版 mpkg Player 的差别

| | mpkg Player（master） | mpkg Unpacker（本分支） |
|---|---|---|
| 定位 | 播放 `.mpkg` 里的视频 | 只解包 `.mpkg` |
| 解包后 | 缓存视频并播放，支持进度 / 逐帧 / A-B / 倍速 | 原样写出全部条目，不播放 |
| 缓存 | 2GB LRU 解包缓存 | 无缓存 |
| 导出 | mp4 / 全部素材 / Android 相册 | 无（解包即输出到文件夹） |
| 应用标识 | `com.mpkg.mpkg_player` / `mpkg_player.exe` | `com.mpkg.mpkg_unpacker` / `mpkg_unpacker.exe`（可与原版并存） |
| 界面 | 粉绿 Apple 风 + 夜间主题 | 同款界面（文案改为解包） |

## 开发

```bash
flutter pub get
flutter analyze
flutter test

# Windows（没开开发者模式时先建插件 junction）
powershell -ExecutionPolicy Bypass -File scripts\link_plugins_junction.ps1
flutter build windows --release --no-pub

# Android
flutter build apk --release --no-pub
```

目录结构：

```
lib/
├─ main.dart                入口 + 主题装配
├─ core/
│  ├─ mpkg.dart             PKGM0014 解析 / 安全路径 / readEntryBytes / extractEntryToSync
│  ├─ unpack.dart           封包概要 + Isolate 解包引擎（独立输出文件夹 / 进度）
│  ├─ unpack_store.dart     解包记录持久化（不保存、不操作解包出的文件）
│  └─ common.dart           体积格式化 / AppSettings（夜间主题）/ OpenRequestChannel
└─ ui/
   ├─ style.dart            日间粉绿 / 夜间浅蓝浅粉主题规范 + Kicker / PillTag / PastelBar
   └─ unpack_page.dart      主页面 + 解包面板 + 设置面板
```

工具：`tools/make_mpkg.py`（打包 / 解包 / 列表，用于生成测试封包）。

## 已知限制

- 只做解包：没有播放 / 预览 / 转码 / 重新打包；
- Android 输出固定在应用专属 Downloads 根目录，不能像 Windows 那样选择任意目录；
- 非 PKGM0014 容器、加密或未知版本的封包不支持；
- APK 使用 debug 签名；Windows exe 未做代码签名。

## License

MIT
