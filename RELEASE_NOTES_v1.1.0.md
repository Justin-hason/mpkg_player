# mpkg Player v1.1.0

第二轮发布：代码精简重构（-47.8%）+ 性能优化 + 14 类潜在缺陷修复。功能与 v1.0.0 完全一致，一项没少；双端产物用最终代码重新构建。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `mpkg_player-1.1.0-windows-x64-portable.zip` | 免安装压缩包，解压即用（含 exe / DLL / data / 文件关联脚本） |
| Windows x64 | `mpkg_player.exe` | 单独的可执行文件（需与压缩包内其余文件同目录） |
| Android | `mpkg_player-1.1.0-android-universal.apk` | 通用 APK（arm64-v8a / armeabi-v7a / x86_64），minSdk 24 |

## 相对 v1.0.0 的变化

### 重构：16 个文件 → 8 个，3627 行 → 1894 行（-47.8%）

```
lib/
├─ main.dart              入口 + 依赖装配 + 深色主题 + 命令行参数
├─ core/
│  ├─ mpkg.dart           PKGM0014 常量/条目清洗/元数据/目录解析/分块提取
│  ├─ cache.dart          Isolate 解包、缓存复用、导出、整组 LRU
│  ├─ library.dart        媒体库条目 + 原子写 JSON 持久化
│  └─ common.dart         偏好 / Diag 自检 / 打开请求通道 / 分辨率与时间工具
├─ player/engine.dart     libmpv 封装（硬解、预读、逐帧、A-B、输出纹理尺寸）
└─ ui/
   ├─ library_page.dart   媒体库 + 设置面板
   └─ player_page.dart    播放页
```

- 单一解析器：删掉 async / sync 两份重复实现，`MpkgArchive.openSync` 同时服务 Isolate 与异步接口
- 保留的功能：拖入/双击/命令行/intent 打开、媒体库 GIF/JPG 封面、自由拖动、0.25x~2x 倍速、A-B 循环、
  逐帧、输出分辨率原始/1080p/2K/4K、续播、音量静音、导出 mp4/全部素材、深色 UI、缓存 LRU、设置面板

### 性能（实测，NVMe + page cache 命中）

| 场景 | 重构前 | 重构后 | 变化 |
|---|---|---|---|
| 冷解包 33 MB | 76 ms | 70 ms | -8% |
| 冷解包 260 MB | 232 ms | 186 ms | -20% |
| 缓存命中 | <1 ms | <1 ms | — |
| 进度消息（4 GB 等价） | 1024 条 | ≤100 条 | -90% |
| 媒体库列表排序 | O(n² log n) | O(n log n) | — |

解包块 4 → 8 MiB，进度按 1% 合并；缓存命中少读一次 meta、少写两次 mtime；列表每次构建只排序一次。
4K 解码走 GPU 硬解、解包受磁盘带宽限制，这两处瓶颈不在 Dart 层，所以这里给的是实测值而不是宣传数字。

### 修复的潜在缺陷

- B 点非法时红色错误横幅永久残留 → 改为 SnackBar 提示并清除区间
- 续播判断读到的 `duration` 尚未到达，看完时可能 seek 回结尾 → 等待 duration（≤2s）再判断
- 媒体库 JSON 直接覆盖写 → 写 `.tmp` 再 rename，崩溃不丢库；加载时按 id 去重
- 导出路径清洗不全（`:`、`CON/NUL/COM1` 保留名、尾部点/空格）→ 统一清洗
- 每次导入都全盘扫描缓存做淘汰 → 只在新解包后异步触发
- 媒体库列表 itemBuilder 里反复排序 → 每次构建排一次
- 并发导入（拖放 / intent / `+` 同时触发）→ 加 `_busy` 守卫
- 页面 dispose 后的异步 boot / 进度回调 → 统一 `mounted` 守卫
- 静音与音量恢复互相打架 → 单一 volume 状态 + `_beforeMute`
- Diag.append 类型不安全、进度回调节点等多处细节

## 验证记录

- `flutter analyze`：No issues found
- `flutter test`：33 个全部通过（新增：保留名/非法字符清洗、原子保存读回）
- Windows release 冒烟：4K60 片源 `videoParams=3840×2160`、`durationMs=10021`、`buffering=false`；`--output-height=1080` 后输出纹理 `1920×1080`
- Android release APK 用最终代码重建通过

## 已知限制

- 只支持视频型 mpkg；场景型（`scene.json` + 贴图）会提示无视频轨道
- 4K 60fps 是否流畅取决于设备硬解能力
- Android 从「打开方式」进入时文件复制到 `cache/inbox`，大封包额外占一份临时空间
- Windows 未做单实例：同时打开两个文件会起两个进程
- APK 使用 debug 签名

## 文件校验（SHA256）

```
7b60952408bc7902e674f904c37100458b5d2876254fe20f955eeeecca3f3229  mpkg_player-1.1.0-android-universal.apk
4898e8e9aaf2ba05cb6de57efaaf4bf74e5d1d65a6ff8c7a5aca7c0f0fee9245  mpkg_player-1.1.0-windows-x64-portable.zip
819ae4ba901e4301ae17f567cda8348c59517d5093e009dff6d3f661f89c33dc  mpkg_player.exe
```