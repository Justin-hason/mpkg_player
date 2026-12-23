# mpkg Unpacker v0.1.0

**mpkg 基础解包工具**：只解包 `.mpkg`，原样落盘，不播放、不转码、不改写解出的文件。UI 复刻 mpkg Player（日间粉绿 Apple 风 + 夜间浅蓝浅粉低亮度主题）。

> 这是从 mpkg Player v1.3.1 派生出来的独立工具分支（`feat/mpkg-unpacker`），应用标识为 `com.mpkg.mpkg_unpacker` / `mpkg_unpacker.exe`，可与 mpkg Player 并存。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_unpacker-0.1.0-windows-x64-portable.zip` | 免安装压缩包，解压后运行 `mpkg_unpacker.exe`（含文件关联脚本和使用说明） |
| Windows x64 | `mpkg_unpacker.exe` | 单独的可执行文件（需与压缩包内其它文件同目录） |
| Android | `mpkg_unpacker-0.1.0-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），Android 7.0 及以上 |

## 功能

- 导入 / 拖入 `.mpkg` → 解包面板列出封包内全部条目（名字 + 大小）→ 一键解包
- **逐字节原样写出**：不播放、不转码、不解析视频、不缓存；写出后本工具不再读取、改名、移动或删除这些文件
- **每次解包新建独立子文件夹**（`标题`、`标题 (2)`…），不覆盖、不修改已有文件；中途失败只清理本次新建的文件夹
- 解包记录持久化（标题、体积、条目数、上次输出位置）；清空记录 / 移除记录只动记录，不动原始封包和已解出的文件
- 路径安全清洗（防路径穿越 / 非法字符 / Windows 保留名）；同名或仅大小写冲突的条目自动改成 `名字 (2).ext`，两个都保留
- 8 MiB 分块流式解包，Isolate 中执行，进度实时更新；支持超过 2GB 的视频条目
- 平台能力：Windows 拖放 / 文件夹选择 / 打开输出文件夹 / 单实例；Android 系统文档选择器 / 打开方式 / 分享
- 日间 / 夜间双主题（月亮/太阳按钮，设置里也可切换，记住选择）

## 与原版 mpkg Player 的差别

- 去掉了 media_kit/libmpv 播放内核、播放页、播放进度、2GB 解包缓存、相册导出
- 界面样式与交互风格复刻原版：kicker、大标题、pill 标签、圆角卡片、粉→薄荷渐变进度条、夜间主题
- 解包规则与安全路径清洗沿用原版 `mpkg.dart`
- 输出位置：Windows 默认 `文档\mpkg_unpacked\<标题>\`（可在解包面板「更换…」）；Android 为应用专属 Downloads 的 `mpkg_unpacked/<标题>/`

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：29 个全部通过（PKGM 解析、逐字节一致解包、重名/大小写冲突、路径穿越清洗、独立输出目录、记录持久化、组件、夜间主题）
- `flutter build apk --release`：成功，`versionName=0.1.0`，APK ≈ 48.4 MB
- `flutter build windows --release`：成功，`mpkg_unpacker.exe`
- 2.2GB 合成封包实测：解包 936ms，输出文件大小与 SHA256 与源条目完全一致，原始封包未改动
- Android 17 模拟器实测：`+` 选择 `.mpkg` → 解包面板 → 开始解包 → 输出文件写入 `Android/data/com.mpkg.mpkg_unpacker/files/Download/mpkg_unpacked/<标题>/`
- Windows 实测：窗口标题 `mpkg Unpacker`、记录写入 `unpacker.json`、第二个实例退出并成功把封包转交已有窗口

## 已知限制

- 只做解包：没有播放 / 预览 / 转码 / 重新打包
- Android 输出固定在应用专属 Downloads 根目录，不能像 Windows 那样选择任意目录
- 非 PKGM0014 容器、加密或未知版本的封包不支持
- APK 使用 debug 签名；Windows exe 未做代码签名

## 校验

`SHA256SUMS.txt` 可核对下载完整性（Windows 可用 `certutil -hashfile <文件> SHA256`）。

## 文件校验（SHA256）

```
ce319780790acceea3baa7de4b950a5bf6b1ddc05b680b144af15f534fe803a1  mpkg_unpacker-0.1.0-android-universal.apk
66180bd32dac22993fe05a26df7c5cb5e8c3e16c8894a5c152e83fa7bf300683  mpkg_unpacker-0.1.0-windows-x64-portable.zip
2acabb8b2f1ca571efaa5e82c966f89d52c03189801fe947a38564d445b4a910  mpkg_unpacker.exe
```