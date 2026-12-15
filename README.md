<div align="center">

<img src="docs/assets/banner.svg" alt="mpkg Player" width="100%"/>

**你收藏的壁纸，凭什么只能在桌面发呆？**

![platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows-3DDC97)
![flutter](https://img.shields.io/badge/flutter-3.50-02569B)
![engine](https://img.shields.io/badge/engine-media__kit%20(libmpv)-orange)
![release](https://img.shields.io/badge/release-v1.3.0-3DDC97)
![tests](https://img.shields.io/badge/tests-33%20passed-brightgreen)

[⬇️ 下载体验](https://github.com/Justin-hason/mpkg_player/releases/latest) · [📖 设计与实测](docs/DESIGN.md) · [🧾 重构记录](docs/REFACTOR.md)

</div>

---

## 🎬 宣传片里长什么样

<img src="docs/assets/promo-cover.jpg" alt="mpkg Player 80 秒发布片封面：打开。播放。就这么简单。" width="100%"/>

80 秒发布片（1920×1080 / 60fps，粉绿 Apple 风）一口气讲完：**打开 → 本地解包 → 拖动 / 逐帧 / A-B 循环 → 分辨率 → 续播 / 导出 → 双端参数**。
12 个关键节拍一图流：

<img src="docs/assets/promo-beats.jpg" alt="宣传片 12 个关键节拍" width="100%"/>

## 🎨 界面也照这套风格重做了（日间 / 夜间双主题）

<p align="center">
<img src="docs/assets/icon.png" alt="mpkg Player 应用图标" width="88"/>
</p>

应用图标换成了这只粉粉的播放小方块（Android 自适应图标 + Windows ico 同步更新，见 `docs/assets/icon.png`）。

**☀️ 日间（宣传片粉绿 Apple 风）**

<p align="center">
<img src="docs/assets/ui-library.jpg" alt="Android 媒体库：奶油白 → 粉 → 薄荷绿" width="42%"/>
&nbsp;&nbsp;
<img src="docs/assets/ui-player.jpg" alt="Android 播放页：墨绿底 + 粉薄荷渐变控制条" width="42%"/>
</p>

**🌙 夜间（浅蓝 + 浅粉，低亮度，夜里看不刺眼）**

<p align="center">
<img src="docs/assets/ui-night-library.jpg" alt="Android 媒体库（夜间）：夜蓝底 + 浅蓝浅粉" width="42%"/>
&nbsp;&nbsp;
<img src="docs/assets/ui-night-player.jpg" alt="Android 播放页（夜间）：更深的夜蓝底 + 浅蓝→浅粉控制条" width="42%"/>
</p>

- 媒体库：日间是奶油白 / 粉 / 薄荷绿渐变；夜间换成夜蓝渐变 + 压暗中低亮度文字，卡片变成深蓝玻璃感
- 播放页：日间墨绿底；夜间压成更深的夜蓝底，播放键 / 进度条 / 激活态换成浅蓝 → 浅粉渐变
- 切换方式：右上角月亮 / 太阳按钮一键切换，或「设置 → 夜间主题」；选择会记住（`ui.night`）
- 文案排版也学宣传片：拉开字距的 kicker、大标题「打开。播放。就这么简单。」、pill 标签

> Windows 与 Android 共用同一套 Flutter 主题，两端长得一样好看。配色直接取自宣传片：
> `#FBF1F0 / #F9F2F2 / #E9F0EB`（浅色）· `#0F1613 / #18211D / #26332D`（墨绿）· `#F29CB4 / #F3B0C4 → #A8E1CF`（粉 → 薄荷）

## 一场扎心的小剧场 🥲

> 你在 Wallpaper Engine 里刷到一张绝美壁纸，心动，订阅，导出。
> 拿到手的是一个 `.mpkg` 文件。
> 双击——"要用什么打开？" 你选了播放器，播放器一脸茫然："这啥？"
> 想截 30 秒当手机壁纸？得会剪辑。
> 想看看第 1145 帧长什么样？拖动条只会装死。

**mpkg Player 就是来收拾这个烂摊子的。** 它不装壁纸引擎，只做一件特别朴素的事：**把 `.mpkg` 里的视频掏出来，用 libmpv 放给你看** —— 顺便让"看片子"这件事变得很爽。

<img src="docs/assets/mascot.svg" align="right" width="170" alt="mpkg Player 吉祥物"/>

## 为什么是它？😌

| 你的痛点 😤 | 它怎么治 |
|---|---|
| `.mpkg` 系统不认识，到处找工具还看它脸色 | 拖进窗口就播；双击关联、命令行、安卓「用其他应用打开」都行 |
| 转码站又慢、压画质、还带水印 | **本地解包，流拷贝不转码**，4K 原样播 |
| 播放器拖进度条像抽奖 | 解出来就是普通 mp4，拖到哪播到哪 |
| 想裁一小段循环播放 | A-B 循环 + 逐帧，圈重点一样简单 |
| 4K 风扇起飞 | 硬解 + 预读缓冲，还能降到 1080p / 2K 输出 |
| 看一半退出，下次从头来 | 自动记住播放位置；快看完还会体贴地从头开始 |

## 它能干什么 🎮

- 🎬 **打开即播**：拖入 / 双击 / 命令行 / Android「用其他应用打开」`.mpkg`，导入即开播
- 🗂 **媒体库**：动图封面（`preview.gif`，真实封包里的 `preview.jpg` 也认）、标题、时长、进度条
- 🎚 **播放控制**：自由拖动、逐帧（`,` / `.`）、0.25x~2x 倍速、A-B 循环
- 🖥 **输出分辨率 原始 / 1080p / 2K / 4K**：运行时切换，缩的是输出纹理不是解码，弱机友好
- ⏯ **记得你看到哪**：每 5 秒落盘，退出再进接着看；距结尾 3 秒内算看完，从头播
- 🔊 **音量 / 静音**、**导出 mp4**（桌面可选保存位置；Android 直接存进系统相册 `Movies/mpkg Player`）、**一键导出封包里全部素材**（Android 上图片进 `Pictures/mpkg Player`、视频进 `Movies/mpkg Player`）
- 🪟 **Windows 单实例**：已有窗口在跑时，再次双击/命令行打开别的 `.mpkg` 会转交给那个窗口播放，不再起第二个进程
- 🌙 **日间 / 夜间双主题**：日间是粉绿 Apple 风，夜间切到浅蓝 + 浅粉、整体亮度更低，夜里看片不刺眼（月亮按钮或设置里切换）
- 🧹 缓存上限 2 GB，按最近访问整组 LRU 淘汰，硬盘不被撑爆
- 🚫 场景型 mpkg（`scene.json` + 贴图）不做，会明确告诉你"没有可播放的视频轨道"，不糊弄


## 🍿 说人话：跟安卓版 Wallpaper Engine 比，差在哪、强在哪？

> 一句话：**安卓版 Wallpaper Engine 是「把画面挂在桌面上」的工具，mpkg Player 是「把 `.mpkg` 里的视频当片子看」的播放器。**
> 想设桌面壁纸 → 用 WE；想把导出的封包从头看到尾、拖来拖去反复看 → 用我们。

| 你在干嘛 | 安卓版 Wallpaper Engine | mpkg Player |
|---|---|---|
| 主职 | 商店 + 桌面 / 锁屏的动态壁纸，选一张挂着 | 打开 `.mpkg`，解出视频当普通视频看 |
| 看片进度条 | 壁纸没有「看到第几分钟」的概念 | 想拖就拖，松手才 seek |
| 倍速 | 壁纸不讲倍速 | 0.25x ~ 2x |
| 逐帧 | 没有 | 有，`,` 上一帧 / `.` 下一帧，一帧一帧品 |
| A-B 循环 | 没有 | 圈一段，反复再看 |
| 看到哪记到哪 | 不适用 | 自动记住，退出再进接着来；快看完自动从头 |
| 导出 | 目标是贴到桌面 | 一键导出 mp4 / 全部素材，拿去哪都能播 |
| 4K / 分辨率 | 跟着设备走，管不了 | 原始 / 1080p / 2K / 4K 手动调，弱机也能稳 |
| 网络 | 核心是订阅和库 | 纯本地，不登录、不联网、不传文件 |
| 后台占用 | 当壁纸就得一直跑 | 不看就退出，不挂着 |
| 价格 | 商店付费（以页面为准） | MIT，开源免费 |

**观片那些事，直白点说（懂的都懂）🫣**

- 你躺床上想重看刚导出的 4K 封包，WE 只会把它挂在桌面上——想倒退 5 秒都做不到；我们这儿想拖就拖、能 0.25x 慢慢看、能一帧一帧停在最精彩那一帧，还能 A-B 反复看同一段。
- 想换个口味？媒体库里封面、时长、看到哪全列着，点一下接着播，不用回桌面滑壁纸。
- 看完还想留着？mp4 / 全部素材一键导出，手机相册、别的播放器随便用。
- 不想它一直耗电？我们不是常驻服务，不开就不占资源，也不替你做桌面壁纸。

**它不干的事也写清楚**：不设桌面壁纸、不做锁屏动画，也不渲染场景型 mpkg（`scene.json` + 贴图）——这些请找 WE。
这货的定位就一句话：**本地、好用、功能齐全的 mpkg 播放器。**

## 三种打开方式 🚀

### Windows（免安装）

1. 去 [Releases](https://github.com/Justin-hason/mpkg_player/releases/latest) 下载 `mpkg_player-1.3.0-windows-x64-portable.zip`
2. 解压，双击 `mpkg_player.exe`
3. 把 `.mpkg` 拖进窗口，搞定
4. 想双击直接开？在解压目录运行 `associate_mpkg.ps1`（只写当前用户注册表，无需管理员）

### Android

1. 下载 `mpkg_player-1.3.0-android-universal.apk` 安装
2. 右上角 `+` 选文件，或在文件管理器里「用其他应用打开」
3. 4K 压力大？播放页右下角把输出分辨率点到 2K / 1080p

### 命令行（给折腾党）

```powershell
mpkg_player.exe "D:\某处\壁纸.mpkg"
```

## 它肚子里长啥样 🧩

<div align="center">
<img src="docs/assets/flow.svg" alt="工作流：mpkg → 解包缓存 → mp4 → libmpv" width="92%"/>
</div>

> `.mpkg` 是盒子，`mp4` 是宝贝，`libmpv` 是放映机。就这。

```
lib/                       9 个文件、约 2200 行
├─ main.dart               入口 + 主题 + 命令行参数
├─ core/
│  ├─ mpkg.dart            PKGM0014 解析 / 路径清洗 / 元数据
│  ├─ cache.dart           Isolate 解包 / 缓存复用 / 导出 / LRU
│  ├─ library.dart         媒体库 + 原子写持久化
│  └─ common.dart          偏好 / 自检 / 打开通道 / 小工具
├─ player/engine.dart      libmpv：硬解、预读、逐帧、A-B、纹理
└─ ui/
   ├─ style.dart           粉绿 Apple 风设计规范（取自宣传片）
   ├─ library_page.dart    媒体库 + 设置面板
   └─ player_page.dart     播放页
```

## 一些数字，不吹牛 📊

- 冷解包 33 MB：**76 ms → 70 ms**；260 MB：**232 ms → 186 ms**（实测，NVMe）
- 缓存命中：**<1 ms**
- 测试：**33 个全过**；`flutter analyze` 0 issue
- 4K60 H.264（3840×2160）实测：`durationMs=10021`、`buffering=false`
- 重构：16 个文件 → 9 个（含新增的 `ui/style.dart` 风格规范），全部功能一个没少；宣传片风格 UI 重绘后约 2250 行

> 解码走 GPU 硬解、解包受磁盘带宽限制，"全链路 10 倍"这种话我们不说，实测数据见 [docs/REFACTOR.md](docs/REFACTOR.md)。

## 常见问题 🤔

<details>
<summary><b>为什么不做成壁纸引擎 / 不支持场景型？</b></summary>

场景型要整套 Wallpaper Engine 场景渲染器（贴图 + 着色器 + 脚本），是另一个量级的工程。我们只把"视频型封包当视频播"做透。
</details>

<details>
<summary><b>4K 还是卡？</b></summary>

先看设备。4K60 软解在手机上必然掉帧，这是硬件天花板；能硬解就硬解，还不行就把输出分辨率降到 2K / 1080p。
</details>

<details>
<summary><b>APK 为什么是 debug 签名？</b></summary>

方便你直接装。要正式分发，配自己的 keystore 重新 `flutter build apk --release` 就行。
</details>

<details>
<summary><b>安卓打开时为什么多占一份空间？</b></summary>

系统给的是 `content://`，没有真实路径，只能先复制进 `cache/inbox`；系统回收缓存时会清掉。
</details>

<details>
<summary><b>会不会把我的壁纸包传上网？</b></summary>

不会。解包、播放、导出全程本地；媒体库和缓存只存在你自己的应用数据目录里。
</details>

<details>
<summary><b>Android 模拟器里视频画面是黑的？</b></summary>

这是模拟器 gfxstream EGL 的限制：mpv 的 `gpu-context=android` 在模拟器上创建渲染上下文失败
（logcat 可见 `GFXSTREAM ... EGL_BAD_ATTRIBUTE`），进度条和时长都在走，只是没有画面。
已试过 `-gpu host` / `swiftshader_indirect`、关闭 Impeller、关闭硬解，均无效。
遇到这种情况，请装到真机上查看；如果真机也黑，带 logcat 提 issue。
</details>

<details>
<summary><b>Android 上导入大封包会不会卡死 / 闪退？</b></summary>

v1.1.1 起 Android 的「+」改用自带系统文档选择器（`ACTION_OPEN_DOCUMENT`），
后台线程按 1MB 缓冲流式复制到 `files/mpkg_inbox`，不把整个文件读进内存；
旧版用 `file_selector` 会一次性 `new byte[size]`，几百 MB 的 4K 壁纸包会直接 OOM 闪退。
</details>

## 快捷键 ⌨️

| 键 | 动作 |
|---|---|
| `空格` | 播放 / 暂停 |
| `←` / `→` | 后退 / 前进 5 秒 |
| `Shift + ←/→` | 后退 / 前进 30 秒 |
| `,` / `.` | 上一帧 / 下一帧 |
| `A` / `B` / `C` | 记 A 点 / 记 B 点 / 清除区间 |
| `M` | 静音 |
| `[` / `]` | 音量 -5 / +5 |

## 输出分辨率到底是什么 🖼

改的是**视频输出纹理**的尺寸（不是解码分辨率）：

| 档位 | 输出纹理 | 适合谁 |
|---|---|---|
| 原始 | 跟随视频（4K 片源 = 3840×2160） | 默认，画质最好 |
| 1080p | 1920×1080 | 弱 GPU / 小屏 / 远程桌面 |
| 2K | 2560×1440 | 折中 |
| 4K | 3840×2160 | 上限锁 4K（8K 片源也压到 4K 出图） |

选择会记住（`player.outputHeight`）；命令行 `--output-height=1080` 可用于排障。

## 自己编译 🔧

```bash
flutter pub get
flutter build windows --release   # build\windows\x64\runner\Release\mpkg_player.exe
flutter build apk --release       # build\app\outputs\flutter-apk\app-release.apk
```

- 需要：Flutter 3.50+ / Dart 3.14+；Windows 需 VS2022 + "使用 C++ 的桌面开发"；Android 需 Android SDK + JDK 17
- 首次构建要从 GitHub Releases 拉 libmpv / ANGLE（Windows 约 20–40 MB，Android 四个 ABI 的 jar）
- 没开 Windows 开发者模式会报 `requires symlink support`：先 `flutter pub get`，再跑 `scripts\link_plugins_junction.ps1`，然后 `flutter build windows --release --no-pub`
- 下载卡住？`media_kit` 的二进制、Gradle 代理、`lintVital` 崩溃的解法都写在文末「踩坑备忘录」

## 测试与工具 🧪

```bash
flutter test                                    # 35 个测试：解析 / 缓存 / 导出 / LRU / 分辨率 / 组件
python tools/make_fixtures.py                   # 生成 1080p / 2K / 4K 测试封包（需 ffmpeg）
powershell -File scripts\smoke_test_windows.ps1 # 启动 exe + 传封包 + 读自检指标
python tools/make_mpkg.py pack out.mpkg wallpaper.mp4 project.json preview.gif
python tools/make_mpkg.py list out.mpkg
python tools/make_mpkg.py unpack out.mpkg out_dir
```

`mpkg_player.exe xxx.mpkg --diag=artifacts\diag.json` 会把 `videoParams / durationMs / positionMs / buffering` 写成 JSON，
自动化脚本据此断言"真的解包、真的出画"。

## 踩坑备忘录 🕳️

<details>
<summary><b>1）<code>Building with plugins requires symlink support</code>（Windows）</b></summary>

Flutter 要给插件建符号链接，需要开发者模式或管理员权限。两条路：

```powershell
# A. 开启开发者模式
start ms-settings:developers
# B. 用 junction 绕过（不需要任何特权）
flutter pub get
powershell -ExecutionPolicy Bypass -File scripts\link_plugins_junction.ps1
flutter build windows --release --no-pub
```

顺序很重要：junction 必须在 `flutter pub get` 之后建。
</details>

<details>
<summary><b>2）CMake 卡在下载 libmpv / ANGLE</b></summary>

`media_kit_libs_windows_video` 首次配置会从 GitHub Releases 拉：

```
mpv-dev-x86_64-20230924-git-652a1dd.7z   md5 a832ef24b3a6ff97cd2560b5b9d04cd8
ANGLE.7z                                 md5 e866f13e8d552348058afaafe869b1ed
```

手动下好放到 `build/windows/x64/`（文件名和 MD5 要一致），CMake 会跳过下载直接解压。
</details>

<details>
<summary><b>3）Android 卡在下载 libmpv-android jar</b></summary>

`media_kit_libs_android_video` 的 Gradle 任务会下 4 个 ABI 的 jar 到 `build/media_kit_libs_android_video/v1.1.7/`：

```
default-arm64-v8a.jar    83df25b61193af8fa815e373143ac9af
default-armeabi-v7a.jar  22e21526fefc0a2b8f17adbec9f57590
default-x86_64.jar       6fa26bf0459b11f1c0b0dbc29e5b940d
default-x86.jar          0d742b756dc9d1fcd84ea271d8b68f32
```

手动放好（MD5 一致）再 `flutter build apk --release` 即可跳过下载。
</details>

<details>
<summary><b>4）Gradle 乱慢 / 拉不动</b></summary>

- 发行版：`android/gradle/wrapper/gradle-wrapper.properties` 的 `distributionUrl` 可换
  `https://mirrors.cloud.tencent.com/gradle/gradle-9.5.0-all.zip`
- 依赖：给 `~/.gradle/gradle.properties` 配代理
  ```
  systemProp.http.proxyHost=127.0.0.1
  systemProp.http.proxyPort=你的代理端口
  systemProp.https.proxyHost=127.0.0.1
  systemProp.https.proxyPort=你的代理端口
  ```
</details>

<details>
<summary><b>5）<code>lintVitalAnalyzeRelease</code> 报 <code>NoSuchMethodError: JavaDocParser.parseDataItem</code></b></summary>

AGP 9 的 lint（CommentDetector）与当前 Kotlin 2.4 的兼容 bug，出在插件源码里。
`android/build.gradle.kts` 已把所有 `lintVital*` 任务禁用，release 产物不受影响；代码质量交给 `flutter analyze` + `flutter test`。
</details>

## 已知限制 🙃

- 只支持视频型 mpkg（`wallpaper.mp4` 或任意名字的视频条目）；场景型不渲染
- 4K 60fps 是否流畅取决于设备硬解能力
- Android「打开方式」/ 选择器进入时会复制到 `files/mpkg_inbox`，大封包额外占一份空间（从媒体库移除条目时会清理副本）
- 部分 Android 模拟器（gfxstream EGL）上 mpv 渲染上下文创建失败，表现为「有进度没画面」，属模拟器限制
- 单个封包解出的视频超过缓存上限（默认 2 GB）时会独占缓存：保护最近一组不被自动清理，其它条目让位；手动「清空缓存」仍可清掉
- APK 用 debug 签名，正式分发请自行配 keystore
- 真实 Wallpaper Engine 封包里的视频名可以任意、预览图也不一定是 gif —— 这两点都做了回退（从"最大视频条目"和"preview* 图片"兜底）

## License

MIT，拿去玩。

<div align="center">
<img src="docs/assets/mascot.svg" width="110" alt="mascot"/><br/>
<i>mpkg Player —— 让收藏的壁纸，能好好播完一次。</i>
</div>
