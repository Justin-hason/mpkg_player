# mpkg Player v1.3.1

稳定性 + 工作流增强版：修掉超大封包被缓存上限误删等 8 个真实缺陷；Android 导出直接进相册；Windows 单实例（再次打开封包交给已开的窗口）。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.3.1-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.3.1-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 本版变化

### 缺陷修复（大资源 / 边界场景）

- **超大封包被缓存上限误删**：单个 4K 封包解出的视频可能超过 2GB 缓存上限，旧逻辑会把刚解出来的唯一一组删掉（大视频资源播不了 / 每次打开都重新解包）。现在永远保留最近访问的一组（导入时保护刚解出的缓存）
- 原始 `.mpkg` 被移动 / 删除后条目变死链：缓存视频仍存在时直接播缓存，否则明确提示
- 文件损坏 / 编码不支持 / 权限错误导致播放页静默黑屏：`_boot` 加 try/catch，错误显示在可点击关闭的横幅里
- 切后台 / 锁屏后视频还在播放：进后台自动暂停并保存进度，回前台恢复
- `library.json` 并发写竞态（5 秒进度保存、touch、upsert 共用同一个 `.tmp`）：保存改为串行队列
- 从媒体库移除条目只删 mp4、留下封面/json 孤儿文件：整组清理
- 错误横幅点不掉：点击即关闭

### Android 导出到相册（MediaStore）

- 「导出 mp4」→ 直接保存到系统相册 `Movies/mpkg Player/<标题>.mp4`（复用已解包缓存，不重复拷贝）
- 「导出全部素材」→ 视频进 `Movies/mpkg Player`、图片进 `Pictures/mpkg Player`，`project.json` 等其它素材仍放应用专属 Downloads 并提示路径
- Android 10+ 走 MediaStore 无需权限；Android 9 及以下申请写外部存储权限

### Windows 单实例

- 再次双击 / 命令行打开另一个 `.mpkg` 时，不再起第二个进程：把路径通过 `WM_COPYDATA` 转交给已有窗口并按原流程导入、播放，同时把已有窗口置前
- 旧窗口未关闭的情况下打开第二个文件，会继续用同一个窗口

### 文档

- README 补充相册导出、Windows 单实例说明；测试数更新为 35；已知限制移除单实例、补充超大封包缓存说明

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：35 个全部通过（新增 2 个缓存边界测试 + 夜间主题断言）
- `flutter build apk --release`：成功，`versionName=1.3.1`
- `flutter build windows --release`：成功
- 真实封包 `3428573866.mpkg`（2.95GB / 3840×2160 / 170.8s）实测：解包 + 播放正常（`durationMs=170751`、`positionMs=10550`、`buffering=false`、无 error），2.75GB 视频组未被缓存上限清理
- Windows 单实例实测：第二个进程退出码 0、只保留 1 个进程，第一实例成功接收并播放转发的封包
- Android 模拟器实测：导出 mp4 与全部素材均写入 MediaStore（`Movies/mpkg Player`、`Pictures/mpkg Player`）
- 真机验证：视频出画正常

## 已知限制

- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android「打开方式」/ 选择器进入时会复制到 `files/mpkg_inbox`，大封包额外占一份空间（移除条目时清理副本）
- 单个封包解出的视频超过缓存上限（默认 2GB）时会独占缓存：保护最近一组不被自动清理，其它条目让位；手动「清空缓存」仍可清掉
- 部分 Android 模拟器（gfxstream EGL）上 mpv 渲染上下文创建失败，表现为「有进度没画面」，属模拟器限制（真机正常）
- APK 使用 debug 签名

## 文件校验（SHA256）

```
64ba5d060fe5a0f758a4b408ee0ba3a90fb0956597461d36ddd5abe626626c58  mpkg_player-1.3.1-android-universal.apk
1615077040b05ba4ccbb81685d574b7befd52ab384590bd4e960d97b8af44111  mpkg_player-1.3.1-windows-x64-portable.zip
72a10a220a83120dafac64d39376cccf199f6eb73bb854e4adece6c6dab8f0e9  mpkg_player.exe
```