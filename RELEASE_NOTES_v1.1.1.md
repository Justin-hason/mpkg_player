# mpkg Player v1.1.1

修复版：解决 **Android 导入文件闪退**，并带来更可爱的 README（横幅 / 吉祥物 / 流程图 + 痛点对照 + 踩坑备忘录）。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.1.1-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.1.1-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 本次修复：Android 导入文件闪退

**根因**：`file_selector_android` 在 Android 上的 `openFiles` 会把整个选中文件读进 Java `byte[]`（`new byte[size]` + `readFully`），再经平台通道传给 Dart。4K 壁纸封包动辄几百 MB，一次性分配直接 `OutOfMemoryError`，进程被杀。解包/解析逻辑本身没有问题。

**修复**：

- Android 的「+」改用应用自己的系统文档选择器（`ACTION_OPEN_DOCUMENT`，可多选）：
  后台线程按 1MB 缓冲**流式复制**到应用私有目录 `files/mpkg_inbox`，全程不把整个文件读进内存
- 复制先写 `.part` 再 rename（不留半截文件），重名自动加编号后缀
- 副本从 `cache/inbox` 迁到 `files/mpkg_inbox`：系统清缓存后媒体库条目不再失效
- SAF 选择器无法按 `.mpkg` 扩展名过滤：Android 选完后改由解析器校验文件头，不再因此报「只支持 .mpkg」
- 从媒体库移除条目时，顺手清理 `files/mpkg_inbox` 中的副本（原始文件不动）
- 桌面端仍用 `file_selector`（Windows 实现无此问题）

## 其他变化

- README 重写：更贴近人的语气、痛点对照表、SVG 横幅/吉祥物/流程图、数字不吹牛、常见问题折叠、踩坑备忘录
- 版本号 `1.1.1+3`

## 功能（与 v1.1.0 一致，一项没少）

- 拖入 / 双击 / 命令行 / Android「用其他应用打开」`.mpkg` 即播，媒体库带 `preview.gif` / `preview.jpg` 封面
- 自由拖动、逐帧、0.25x~2x 倍速、A-B 循环、输出分辨率 原始/1080p/2K/4K、续播、音量/静音
- 一键导出 mp4、导出全部素材、深色 UI、缓存 2GB 整组 LRU、设置面板（硬解/音量/缓存）
- 4K 硬解 + mpv 预读缓存 256MiB；代码 8 个文件、1894 行

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：33 个全部通过
- Windows release 重建成功
- Android release APK 用修复后的代码重建成功（`versionName=1.1.1`）
- 说明：Android 的多选导入路径通过插件源码定位 + 编译 + 单测验证；本机无 Android 设备，未实机点选

## 已知限制

- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android 从「打开方式」/ 选择器进入时文件会复制到 `files/mpkg_inbox`，大封包额外占一份空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 文件校验（SHA256）

```
588e85f82184f16ffb0a61ba7e0d50e98da14b80fb35c21fa6b1ba6b8da85219  mpkg_player-1.1.1-android-universal.apk
04b6278dcfd3c343cd9291cbeba9aeb66030a37982f6d7ae36d7b52263c9d6f4  mpkg_player-1.1.1-windows-x64-portable.zip
33945b708b60e6a0c9741345fc2b3e184940ce9acff2a44b9a0d0457252a0a75  mpkg_player.exe
```