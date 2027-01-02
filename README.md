# PiliPlus TV

[![电视版](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fertcm%2FPiliPlus%2Fandroid-tv%2Ftv.json&query=%24.variants%5B0%5D.versionName&label=TV&color=ba563d)](https://github.com/ertcm/PiliPlus/releases) [![Release 附件下载量（含校验文件）](https://img.shields.io/github/downloads/ertcm/PiliPlus/total?label=Asset%20downloads&color=27766d)](https://github.com/ertcm/PiliPlus/releases) [![GitHub Stars](https://img.shields.io/github/stars/ertcm/PiliPlus?style=flat&color=bd7924)](https://github.com/ertcm/PiliPlus/stargazers)
[![完整版 Android 7.0 起](https://img.shields.io/badge/Full-Android_7.0%2B-278056)](TV.md) [![兼容版 Android 4.0 起](https://img.shields.io/badge/Legacy-Android_4.0%2B-1669a1)](legacy/README.md) [![License](https://img.shields.io/badge/License-GPL--3.0-blue)](LICENSE) [![抵制 Anthropic](https://img.shields.io/badge/BOYCOTT-Anthropic-B42318?style=flat-square)](#boycott-anthropic)

PiliPlus TV 是 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的非官方 Android TV 下游分支。用遥控器就能搜索、选集、播放和调整弹幕。电视版代码在 [android-tv](https://github.com/ertcm/PiliPlus/tree/android-tv) 分支。

## 下载 PiliPlus TV 2.4.4

**Android 7.0 及以上的 ARM 设备选完整版，Android 4.0–6.0.1 或 x86 系列设备选兼容版。** 可在电视「设置 → 关于本机」中查看 Android 版本。

**从 2.4.3 或更早的完整版升级**　ARM 设备请手动下载 2.4.4 完整版，直接覆盖安装一次，不要卸载。旧更新器无法识别架构，自动检查最高仍会显示 2.4.3。x86_64 设备请保留最后支持的完整版 2.4.3（[GitHub](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.3/PiliPlus-TV-2.4.3.apk) · [Gitee](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.3/PiliPlus-TV-2.4.3.apk)），或另装兼容版。两版包名不同，账号、缓存和设置各自独立。

**兼容版 2.4.0 用户请先手动下载 `-Legacy.apk` 覆盖安装一次。** 从 2.4.2 起可在应用内检查更新。兼容版 2.4.2 如果无法连接 Gitee，可通过 GitHub 或手动覆盖升级。

| 选包指南 | 完整版 · 48.8 MiB | 兼容版（Legacy）· 9.1 MiB |
| --- | --- | --- |
| Gitee 国内下载 | **[下载完整版 APK](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4.apk)** | **[下载兼容版 APK](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4-Legacy.apk)** |
| GitHub 下载 | **[下载完整版 APK](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4.apk)** | **[下载兼容版 APK](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4-Legacy.apk)** |
| 适用系统 | Android 7.0 起，API 24+ | 最低 Android 4.0，API 14。推荐给 Android 4.0–6.0.1 的老电视和盒子 |
| 处理器 | ARMv7、ARM64 | ARMv7、ARM64、x86、x86_64 |
| 账号 | 多种登录方式，适合日常使用 | TV 扫码和网页扫码。默认仅本次登录，Android 6.0 起可在系统支持时加密保存 |
| 播放 | ExoPlayer 或 mpv，支持 DASH、多画质和解码器选择 | 系统解码或兼容软解，优先 H.264/AAC MP4。双轨 DASH 仍在试验，直播依赖系统 HLS 支持 |
| 内容与缓存 | 支持动态、番剧、直播、评论、云端记录与离线缓存 | 支持上述浏览和互动功能。离线缓存限普通投稿，下载期间需保持下载页打开 |
| 更新入口 | 设置 → 系统与更新 → 检查更新 | 设置 → 关于 → 检查更新，自动查询 GitHub 和 Gitee 两个来源 |
| 包名 | `com.example.piliplus.tv` | `com.example.piliplus.tv.legacy` |

**Android 7.0 及以上的设备运行较慢？** 先在完整版的「设置 → 外观设置 → 运行模式」选「精简」，减少界面动画和图片内存占用，保留登录、播放画质和互动功能。x86 和 x86_64 设备选兼容版。Android 4.0 以下、ARMv5、ARMv6 和 MIPS 设备没有适配包。

**两版都有** 合集与分 P 切集、自动连播、弹幕和空降助手。兼容版 2.4.2 还补齐了图片表情、楼中楼、私信、UP 主空间、收藏及离线合集。精简模式降低弹幕密度，低内存设备可在播放菜单中手动开启弹幕。详见[兼容版功能与测试记录](legacy/PARITY.md)。

两版可与手机版共存，登录、本机收藏、缓存和设置分别保存。升级同一包名时请直接覆盖安装，卸载会清除本机数据。

**空降助手刷新或投票超时？** 两版默认连接 [bsb.prts.cc](https://bsb.prts.cc)。在播放页「空降助手 → 网络线路」中尝试优先 IPv6、IPv4 备用。只调整空降助手的线路，视频和直播仍遵循全局网络设置。

### 国内下载与更新

[国内发行页](https://gitee.com/ertcm/PiliPlus-TV/releases) · [Gitee 源码仓库](https://gitee.com/ertcm/PiliPlus-TV) · [完整版校验](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.4/SHA256SUMS.txt) · [兼容版校验](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.4/SHA256SUMS-Legacy.txt) · [兼容版源码](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4-Legacy-Source.zip)

从 2.4.4 起，完整版可在默认更新地址下把「下载源」设为 Gitee。若默认清单也无法读取，可按下面的步骤切换到国内更新清单。旧版 ARM 用户请先手动覆盖安装。

1. 依次打开「设置 → 系统与更新 → 检查更新 → 更新地址 → 自定义地址」。
2. 填入下方地址，保存后把「下载源」设为「自动切换」。
3. 返回更新页，选择「在线检查」。这个地址优先从 Gitee 下载安装包，下载失败后尝试 GitHub 的同一份文件。要切回默认渠道，请选「更新地址 → 恢复默认地址」。

```text
https://gitee.com/ertcm/PiliPlus-TV/raw/android-tv/tv-gitee.json
```

兼容版 2.4.2 起使用独立的双源更新，无需填写上面的完整版地址。默认启动时检查，成功后 24 小时内不再自动查询。发现更新后由你确认下载。

[2.4.4 更新说明](https://github.com/ertcm/PiliPlus/releases/tag/tv-v2.4.4) · [安装与遥控器指南](TV.md) · [兼容版操作指南](legacy/README.md) · [兼容性实测](docs/tv-compatibility.md) · [完整版校验](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.4/SHA256SUMS.txt) · [兼容版校验](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.4/SHA256SUMS-Legacy.txt) · [兼容版源码（含 FFmpeg）](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.4/PiliPlus-TV-2.4.4-Legacy-Source.zip)

## 2.4.4 更新内容

- **两版更新下载**　在设置中保存默认渠道，也可以仅为这次下载切换 GitHub 或 Gitee。完整版更新弹窗按菜单键切换，兼容版选择「本次渠道」。切换渠道不会改变安装包类型或校验值。
- **完整版播放**　在播放顺序中选择「仅当前视频分P顺序播放」，最后一 P 播完就停。缓存画质、音质与在线播放分开记忆。改善部分带端口的播放线路、mpv 请求和 HTTP/2 协商回退，退出播放后清理失效的媒体会话。
- **完整版浏览与账号**　推荐首次加载失败时可重试。修正删除历史记录时列表刷新可能导致的误删，限制评论空页连续翻页，支持批量导入本地屏蔽 UID。凭据完整且支持续期的账号会在到期前尝试续期。
- **兼容版登录**　明确区分仅本次登录与加密保存。临时读取失败时保留已加密的登录数据，允许重试。仍默认仅本次登录，加密保存需 Android 6.0 及以上且系统支持。

[反馈问题](https://github.com/ertcm/PiliPlus/issues/new/choose) · [查看已有反馈](https://github.com/ertcm/PiliPlus/issues) · [下载宣传海报](docs/promo/poster.png)

> **手机上也用 PiliPlus？欢迎关注我的另一个项目 [PiliPower](https://github.com/ertcm/PiliPower)。**
>
> PiliPower 保留了 PiliPlus 手机版的触屏操作和 MPV 播放器，继续修补上游当时尚未解决的一些使用问题，也把电视版的部分优化带回了手机。遇到播放卡住、某一段弹幕突然断掉，或离线下载有一集失败时，可以试试它的播放恢复、原生弹幕和分集重试功能。它能与原版共存，也支持从坚果云恢复原版设置。
>
> [查看与上游的详细对比](https://github.com/ertcm/PiliPower#和-piliplus-手机版有什么区别) · [下载手机版](https://github.com/ertcm/PiliPower/releases/latest) · 喜欢的话，欢迎点个 ⭐ Star！

### 升级与反馈

完整版默认每天首次启动时检查更新，确认后才会下载。更新页显示进度和下载路径，允许通知后也能在通知栏查看。若系统未自动打开安装器，点击「安装（选择安装器）」。可在「系统与更新」关闭自动检查，或在「更新地址」恢复[默认更新源](https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv.json)。

合集、分 P、番剧及播放列表支持在播放控制栏直接选择「上一集」「下一集」。在「设置 → 播放器设置」或播放中的「更多设置」切换「播完自动下一集」，开启对应顺序播放，关闭对应播完暂停。自定义过控制栏的用户可在「控制栏按钮」中添加这两个按钮。

安装包默认保存到公共 Download 目录。若系统未打开安装器，可从文件管理器打开已校验的 APK。

两个版本均未开启弹幕文件诊断。旧版 ARM 完整版可覆盖升级到 2.4.4 完整版，升级后不再生成新的弹幕诊断文件。发布包沿用此前的本机调试签名。自行构建的 APK 若签名不同，将无法直接覆盖。

<details>
<summary>使用旧版 DM-Log 的日志反馈问题</summary>

如果已用 2.3.4 DM-Log 复现问题，可以附上已有日志，无需为此降级。日志有助于排查弹幕卡顿、突然消失、加载缓慢、播放黑屏和解码异常。它记录设备型号、Android 版本、分辨率、帧间隔、弹幕进出数量、控件与侧栏状态、分段请求结果及播放器状态。不会记录弹幕原文、完整请求地址或登录凭据，也不会自动上传。

1. 记下视频时间点和按键顺序，例如「02:15 打开选集，连续按下键，返回后弹幕仍卡顿」。
2. 在 `/sdcard/Download/` 查找复现时生成的 `PiliPlus-DM-*.txt`。每次新进程启动会创建新文件，单文件上限约 4 MB。
3. **提交 PR 或 Issue 时，欢迎附上脱敏后的日志。** 如修复了性能问题，建议附上同一设备、同一视频的修复前后记录。请先删除隐私信息，勿上传 Cookie、令牌、登录二维码或完整系统日志。

</details>

[PiliPlus 功能对照](PILIPLUS_PARITY.md) · [blbl-up 功能对照](BLBL_UP_AUDIT.md) · [+16 测试记录](TV_AUDIT.md) · [上游原始说明](README.upstream.md)

## 兼容版 · 2.4.3 界面预览

前六张来自 Android TV 5.1.1 模拟器，最后两张来自 Android 4.0.2 模拟器。标准和精简模式共用同一套布局。

![推荐首页](docs/tv/legacy-243-home-final.png)

![搜索](docs/tv/legacy-243-search-final.png)

![视频详情](docs/tv/legacy-243-detail-final.png)

![设置](docs/tv/legacy-243-settings-final.png)

![番剧索引](docs/tv/legacy-243-cinema-grid.png)

![直播分区](docs/tv/legacy-243-live-page2.png)

![精简模式首页](docs/tv/legacy-243-old-home-final.png)

![精简模式搜索](docs/tv/legacy-243-old-search-final.png)

## 完整版 · 一加 13T 实机截图

横屏使用遥控器方向键操作。点击图片可查看原图。

| 首页推荐 | 视频播放 |
| --- | --- |
| [![首页精选和推荐视频](docs/tv/13t-home.png)](docs/tv/13t-home.png) | [![播放控制栏、原生弹幕和进度热力图](docs/tv/13t-player.png)](docs/tv/13t-player.png) |
| **设置分类** | **弹幕设置** |
| [![从侧栏进入后先选中顶部页签](docs/tv/13t-settings.png)](docs/tv/13t-settings.png) | [![在弹幕设置中调整显示区域、字号与行高](docs/tv/13t-danmaku.png)](docs/tv/13t-danmaku.png) |

设置分类截自 2.3.2，其余画面截自 2.3.1。视频与封面仅用于展示界面。

## 完整版的主要功能

| 场景 | 用法 |
| --- | --- |
| 浏览与搜索 | 侧栏上下移动只改变高亮，按确认进入栏目。切回已浏览的频道或顶部页签时，保留列表和浏览位置。再次确认当前栏目或短按菜单键刷新。长按菜单键打开快捷操作。搜索页提供屏幕键盘、联想和热搜，可把特定类型的搜索结果固定到自定义页。 |
| 视频详情 | 在「通用设置 → 首页封面点击行为」选择「直接播放」或「进入详情页」。长按卡片也可选择「查看详情」，浏览简介、UP 主页、视频 TAG、评论、分 P、合集和相关推荐。 |
| 播放 | 确认暂停或继续，左右短按调整进度，长按逐档加速，松开跳转。按下选择控制栏按钮，菜单键打开右侧播放设置，上下选择、确认进入、返回上一级。左下角的在线人数和右上角的时钟可以独立开关。 |
| 画质选择 | 已登录非会员可选择片源列出的全部画质，包括 4K、HDR、1080P+。游客可尝试 1080P。标为「待解锁」的档位会在选中时请求，若服务端未提供可播放的流，保留当前画质。会员专享剧集仍可能只提供试看。 |
| 弹幕与互动 | 点播和直播默认使用 Android 原生弹幕，可在「设置 → 弹幕设置 → 弹幕引擎」切换为 Canvas 兼容模式。非会员也可看到粉蓝渐变弹幕，发送视频弹幕时可在「颜色」中选择「会员渐变」，发送结果以服务端返回为准。长按控制栏的「弹幕」调节行高、显示区域、字号和不透明度。支持常驻进度条、弹幕热度图、评论与回复、评论图片放大、发评反诈和空降助手。 |
| 个性化 | 支持动态取色、19 种预设主题色、遥控器色球、字体缩放、栏目排序、遥控器快捷键和控制栏按钮排序。 |
| 播放内核 | 默认 Media3 ExoPlayer，可切换到 mpv。遇到 AVC 花屏或切集闪退，可尝试「音视频设置 → 播放器内核 → mpv · 兼容软解」。播放中可分别调整「视频编码」与「解码器」。前者列出当前画质的片源格式，后者可切换硬件优先、兼容硬解或软解。ExoPlayer 还可指定当前格式的设备解码器，初始化失败时允许自动回退，实际使用的解码器见「播放信息」。 |

## 获取源码与构建

```sh
git clone --branch android-tv --single-branch https://github.com/ertcm/PiliPlus.git
cd PiliPlus
```

完整版构建环境使用 Flutter 3.50.3、JDK 21 和 Android SDK 37。请先阅读[构建步骤](TV.md#开发)。上游补丁会修改 Flutter SDK 和依赖缓存，建议为项目准备独立环境。

完整版面向 Android 7.0 及以上的电视和盒子。低版本系统可参考[兼容版构建与验证记录](legacy/README.md)。部分人机验证可能需要鼠标，播放能力取决于设备、片源和账号权限。两版均可在设置中更改或关闭空降助手服务。

## 项目来源与致谢

- 基于 [bggRGjQaUbCoE/PiliPlus 的 7929ad2](https://github.com/bggRGjQaUbCoE/PiliPlus/tree/7929ad2322678278d5e88df0736b3871af00a8aa) 开发，沿用其 Flutter 工程、账号体系、内容接口和播放逻辑。感谢 [PiliPala](https://github.com/guozhigq/pilipala)、[PiliPalaX](https://github.com/orz12/PiliPalaX) 及历代贡献者。
- 本分支合并并适配了 **BLBL 下游项目 [MyMaskKing/blbl-up](https://github.com/MyMaskKing/blbl-up/tree/7bb39bd5affe6227167d75e627cf1c616f55e225)** 的部分功能和源码逻辑，包括三栏搜索、遥控器焦点、影视角标识别、高赞弹幕标识和播放设置。相关逻辑按 PiliPlus 的 Flutter 与 Android 架构移植，具体对应关系见[逐项对照](BLBL_UP_AUDIT.md)。感谢 BLBL 原作者和 blbl-up 维护者。
- 滚动和固定弹幕由 [Android 原生引擎](android/app/src/main/kotlin/com/example/piliplus/TvDanmaku.kt) 绘制，设计参考了 blbl-up 和 [MyBili](https://github.com/chenyyoung/bilibili-MyTVB)。高级弹幕和兼容模式使用 [canvas_danmaku](third_party/canvas_danmaku/README.md) 的电视端修改版，保留上游 PR #20 的满轨处理。感谢 Predidit 和 PiliPlus 分支的贡献者，组件继续采用 [MIT 许可](third_party/canvas_danmaku/LICENSE)。
- 感谢 [media-kit](https://github.com/media-kit/media-kit) 和 [AndroidX Media3](https://github.com/androidx/media) 提供播放能力。兼容版使用 FFmpeg 与 Conscrypt，详见[组件和许可说明](legacy/src/main/assets/notices/Components.txt)。

## 反馈与许可

请先[搜索已有反馈](https://github.com/ertcm/PiliPlus/issues)，再选择[报告故障或建议功能](https://github.com/ertcm/PiliPlus/issues/new/choose)。反馈电视版问题时，请注明完整版或兼容版、版本号、电视或盒子型号、Android 版本、播放器内核和复现步骤。请勿公开账号凭据、登录二维码或未经脱敏的日志。电视版问题请在本 Fork 讨论，避免打扰上游维护者。

本项目与哔哩哔哩及上述项目的官方团队无隶属关系。电视版沿用 PiliPlus 的 [GNU GPL v3.0](LICENSE)。原作者的版权声明和贡献历史保留，第三方组件遵循各自的许可。截图中的视频、封面及商标归各自权利人所有。

## 抵制 Anthropic <a id="boycott-anthropic"></a>

本分支公开谴责 Anthropic，抵制其产品与服务。我们反对未经作者许可将创作者的劳动成果用于商业模型训练或评测，要求 Anthropic 尊重作者对作品用途的选择，公开数据来源并提供有效的退出机制。

这一立场仅代表本分支维护者。PiliPlus 上游、blbl-up 及其他贡献者各自独立。

### 独立作品授权

以下由本分支独立创作、可单独使用的文件采用 [MIT + NO CLAUDE 1.0（MITNC）](LICENSE-MITNC)，许可文本来自 [the-shop/mitnc](https://github.com/the-shop/mitnc/blob/main/versions/MITNC-1.0/LICENSE)。

- 独立工具包括 [弹幕运动分析](tool/tv_danmaku_motion.py)、[弹幕诊断日志分析](tool/tv_dm_trace.py)及其[回归测试](tool/tv_dm_trace_test.py)、[帧时间统计](tool/tv_frame_stats.dart)、[本地模拟服务](tool/tv_block_fixture.py) 和 [APK 校验](tool/verify_tv_apk.ps1)。
- 原创宣传素材包括 [电视版介绍](docs/promo/README.md)、[宣传横幅](docs/promo/tv.svg) 和独立海报（[PNG](docs/promo/poster.png) · [SVG](docs/promo/poster.svg)）。
- 独立测试报告包括 [2.2.1+16 发布前测试记录](TV_AUDIT.md) 的原创文字与编排。

MITNC-1.0 含使用者限制，仅适用于上述独立作品中 ertcm 持有版权的部分。再分发这些作品时请随附完整的 [LICENSE-MITNC](LICENSE-MITNC)。此前版本已授予的许可继续有效。

完整版和兼容版应用仍沿用 [GPL v3](LICENSE)，不附加 MITNC 限制。其他文件的原有许可不变。第三方组件、引用材料、截图内容和商标由各自权利人保留权利。
