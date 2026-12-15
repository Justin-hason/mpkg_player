# mpkg Player v1.3.0

新图标 + 夜间主题版：粉粉的播放小方块成了 App 图标；新增「浅蓝 + 浅粉、低亮度」夜间主题，日间依旧保留宣传片的粉绿 Apple 风。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.3.0-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.3.0-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 本版变化

### 新应用图标

- 粉粉的圆角播放小方块（带眨眼 + 播放徽章）
- Android：`mipmap-anydpi-v26` 自适应图标（背景 `#FFF5F8` + 各密度前景图）+ 五档 legacy 图标
- Windows：`app_icon.ico` 同步替换（16–256 多尺寸）

### 夜间主题（浅蓝 + 浅粉，低亮度）

- 日间：宣传片的粉绿 Apple 风（奶油白 → 粉 → 薄荷绿，播放页墨绿底）
- 夜间：夜蓝渐变 `#151D40 → #101736 → #0E1532`，文字压成冷白 `#D6DEFA` / 次要 `#95A2CB`，卡片深蓝玻璃感
- 夜间强调色：浅蓝 `#A8C3EF` → 淡紫 `#C4B5EC` → 浅粉 `#E6A7C6`（播放键、进度条、A-B 激活态、标签）
- 切换方式：媒体库右上角 🌙 / ☀️ 一键切换，或「设置 → 夜间主题」；选择持久化（`ui.night`），实时生效
- 播放页、媒体库、设置面板、对话框、弹窗菜单全部跟随调色板

### 修复

- AppBar 增加主题按钮后标题行溢出 23px → 标题用 `Flexible + FittedBox` 自适应收缩

### README

- 界面章节改为「日间 / 夜间双主题」，加入应用图标与日/夜两组 Android 实机截图
- 功能列表补充日间 / 夜间双主题说明
- 下载文件名与徽章更新到 v1.3.0

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：33 个全部通过（新增夜间主题切换断言）
- `flutter build apk --release`：成功，`versionName=1.3.0`
- `flutter build windows --release`：成功
- Android 17 模拟器实测：日间界面、切换夜间、夜间媒体库、夜间播放页均正常
- 已知：模拟器 gfxstream EGL 下视频画面黑屏（有进度无画面），真机视频播放待验证

## 已知限制

- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android 从「打开方式」/ 选择器进入时文件会复制到 `files/mpkg_inbox`，大封包额外占一份空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 文件校验（SHA256）

```
e57217af661ee3631f6e677c8fbaa3db1c76876e9a9cb554f6481f7c72b0015c  mpkg_player-1.3.0-android-universal.apk
a73ea5c61fdb9311855b2f2b063986d761a8c4399562682d0dc77bedf1200f25  mpkg_player-1.3.0-windows-x64-portable.zip
0821ff183532e80dfca8a30143682e9e291b4826a9a1fea3781b2d735ce6d4a2  mpkg_player.exe
```