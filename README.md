# PiliPlus TV

[![电视版](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fertcm%2FPiliPlus%2Fandroid-tv%2Ftv.json&query=%24.versionName&label=TV&color=ba563d)](https://github.com/ertcm/PiliPlus/releases) [![Release 附件下载量（含校验文件）](https://img.shields.io/github/downloads/ertcm/PiliPlus/total?label=Asset%20downloads&color=27766d)](https://github.com/ertcm/PiliPlus/releases) [![GitHub Stars](https://img.shields.io/github/stars/ertcm/PiliPlus?style=flat&color=bd7924)](https://github.com/ertcm/PiliPlus/stargazers)
[![Android TV](https://img.shields.io/badge/Android_TV-7.0%2B-3DDC84)](TV.md) [![License](https://img.shields.io/badge/License-GPL--3.0-blue)](LICENSE) [![抵制 Anthropic](https://img.shields.io/badge/BOYCOTT-Anthropic-B42318?style=flat-square)](#boycott-anthropic)

PiliPlus TV 是 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的非官方 Android TV 下游分支。用方向键和确认键就能搜索视频、查看动态、切换分集和管理播放队列。电视版使用独立包名 `com.example.piliplus.tv`，可以与手机版共存。

**电视版代码在 [android-tv](https://github.com/ertcm/PiliPlus/tree/android-tv) 分支。** [下载电视版 APK](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.3.4/PiliPlus-TV-2.3.4.apk) · [备用下载](https://raw.githubusercontent.com/ertcm/PiliPlus/cbefb5610c290403961fe5be25bb872f51503305/PiliPlus-TV-2.3.4.apk) · [发布说明 2.3.4](https://github.com/ertcm/PiliPlus/releases/tag/tv-v2.3.4) · [更新清单](https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv.json)

[反馈问题](https://github.com/ertcm/PiliPlus/issues/new/choose) · [查看已有反馈](https://github.com/ertcm/PiliPlus/issues) · [下载宣传海报](docs/promo/poster.png)

> **手机上也用 PiliPlus？欢迎关注我的另一个项目 [PiliPower](https://github.com/ertcm/PiliPower)。**
>
> PiliPower 保留了 PiliPlus 手机版的触屏操作和 MPV 播放器，继续修补上游当时尚未解决的一些使用问题，也把电视版的部分优化带回了手机。遇到播放卡住、某一段弹幕突然断掉，或离线下载有一集失败时，可以试试它的播放恢复、原生弹幕和分集重试功能。它能与原版共存，也支持从坚果云恢复原版设置。
>
> [查看与上游的详细对比](https://github.com/ertcm/PiliPower#和-piliplus-手机版有什么区别) · [下载手机版](https://github.com/ertcm/PiliPower/releases/latest) · 喜欢的话，欢迎点个 ⭐ Star！

### 两个安装包怎么选

| 安装包 | 用途 |
| --- | --- |
| [PiliPlus-TV-2.3.4.apk](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.3.4/PiliPlus-TV-2.3.4.apk) | **日常使用，推荐下载。** 不写入弹幕诊断文件，应用内默认更新也使用这个版本。 |
| [PiliPlus-TV-2.3.4-DM-Log.apk](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.3.4/PiliPlus-TV-2.3.4-DM-Log.apk) | **排查问题时使用。** 启动后自动在本机 Download 目录写入诊断日志。持续写入会增加少量开销，复现后建议换回普通版。 |

两个包的播放功能、版本号、包名和签名相同，可互相覆盖安装，不能同时安装。无需卸载或清除数据。后缀为 `.sha256` 的文件用于校验下载内容。

### 如何用日志反馈问题

日志能帮助判断弹幕卡顿、突然消失或加载慢发生在哪个环节，也能辅助排查黑屏、缓冲和解码问题。记录内容包括设备型号、Android 版本、分辨率、帧间隔、弹幕进出数量、控件和侧栏状态、分段请求结果及播放器状态。不会记录弹幕原文、完整请求地址或登录凭据，也不会自动上传。

1. 覆盖安装日志版，启动后查看日志路径提示。Android 9 及更早版本如提示存储权限，请允许写入。
2. 复现问题，记下视频时间点和按键顺序，例如「02:15 打开选集，连续按下键，返回后弹幕仍卡顿」。
3. 打开文件管理器，在 `/sdcard/Download/` 找到本次最新的 `PiliPlus-DM-*.txt`。每次新进程启动会创建新文件，单文件上限约 4 MB。
4. **提交 PR（Pull Request）时，欢迎把脱敏后的日志作为附件拖到 PR 描述或评论中。** 如果修复了性能问题，建议附上同一设备、同一视频的修复前后日志。只反馈问题也可以直接[提交 Issue](https://github.com/ertcm/PiliPlus/issues/new/choose)，无需写代码。

请注明版本、设备型号、Android 版本、播放器内核及复现步骤。附件会公开，请先检查内容并删去隐私信息，不要附带 Cookie、令牌、登录二维码或完整系统日志。分享后可手动删除 Download 中的旧文件。

首次安装请使用上方 APK。默认每天首次启动时检查更新，可在「设置 → 系统与更新 → 自动检查更新」关闭。确认后才会下载。更新页显示进度，允许通知后也能在通知栏查看。校验通过后显示安装包路径，可用「安装（选择安装器）」手动选择安装器。已安装的用户可在「设置 → 系统与更新 → 检查更新」手动检查新版。在「项目地址」可扫码、复制链接或打开此分支。自定义更新源会保留，选择「更新地址 → 恢复默认地址」可切回本仓库。

此测试版沿用本机调试签名。自行构建的 APK 若签名不同，Android 将拒绝覆盖安装。

[安装与遥控器指南](TV.md) · [PiliPlus 功能对照](PILIPLUS_PARITY.md) · [blbl-up 功能对照](BLBL_UP_AUDIT.md) · [+16 测试记录](TV_AUDIT.md) · [上游原始说明](README.upstream.md)

## 一加 13T 实机截图

横屏使用遥控器方向键操作。点击图片可查看原图。

| 首页推荐 | 视频播放 |
| --- | --- |
| [![首页精选和推荐视频](docs/tv/13t-home.png)](docs/tv/13t-home.png) | [![播放控制栏、原生弹幕和进度热力图](docs/tv/13t-player.png)](docs/tv/13t-player.png) |
| **设置分类** | **弹幕设置** |
| [![从侧栏进入后先选中顶部页签](docs/tv/13t-settings.png)](docs/tv/13t-settings.png) | [![在弹幕设置中调整显示区域、字号与行高](docs/tv/13t-danmaku.png)](docs/tv/13t-danmaku.png) |

设置分类截自 2.3.2，其余画面截自 2.3.1。视频与封面仅用于展示界面。

## 电视上的主要功能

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

构建环境使用 Flutter 3.50.3、JDK 21 和 Android SDK 37。请先阅读[构建步骤](TV.md#开发)。上游补丁会修改 Flutter SDK 和依赖缓存，建议为项目准备独立环境。

适配目标为 Android 7.0 及以上的电视和盒子。当前主要使用 Android 16 手机横屏模拟遥控器测试。部分人机验证可能需要鼠标，播放能力取决于设备、片源和账号权限。空降助手默认使用第三方服务 [bsb.prts.cc](https://bsb.prts.cc)，可在设置中更改或关闭。

## 项目来源与致谢

- 基于 [bggRGjQaUbCoE/PiliPlus 的 7929ad2](https://github.com/bggRGjQaUbCoE/PiliPlus/tree/7929ad2322678278d5e88df0736b3871af00a8aa) 开发，沿用其 Flutter 工程、账号体系、内容接口和播放逻辑。感谢 [PiliPala](https://github.com/guozhigq/pilipala)、[PiliPalaX](https://github.com/orz12/PiliPalaX) 及历代贡献者。
- 本分支合并并适配了 **BLBL 下游项目 [MyMaskKing/blbl-up](https://github.com/MyMaskKing/blbl-up/tree/7bb39bd5affe6227167d75e627cf1c616f55e225)** 的部分功能和源码逻辑，包括三栏搜索、遥控器焦点、影视角标识别、高赞弹幕标识和播放设置。相关逻辑按 PiliPlus 的 Flutter 与 Android 架构移植，具体对应关系见[逐项对照](BLBL_UP_AUDIT.md)。感谢 BLBL 原作者和 blbl-up 维护者。
- 滚动和固定弹幕由 [Android 原生引擎](android/app/src/main/kotlin/com/example/piliplus/TvDanmaku.kt) 绘制，设计参考了 blbl-up 和 [MyBili](https://github.com/chenyyoung/bilibili-MyTVB)。高级弹幕和兼容模式使用 [canvas_danmaku](third_party/canvas_danmaku/README.md) 的电视端修改版，保留上游 PR #20 的满轨处理。感谢 Predidit 和 PiliPlus 分支的贡献者，组件继续采用 [MIT 许可](third_party/canvas_danmaku/LICENSE)。
- 感谢 [media-kit](https://github.com/media-kit/media-kit) 和 [AndroidX Media3](https://github.com/androidx/media) 提供播放能力。

## 反馈与许可

请先[搜索已有反馈](https://github.com/ertcm/PiliPlus/issues)，再选择[报告故障或建议功能](https://github.com/ertcm/PiliPlus/issues/new/choose)。反馈电视版问题时，请注明分支、版本、电视或盒子型号、Android 版本、播放器内核和复现步骤。请勿公开账号凭据、登录二维码或未经脱敏的日志。电视版问题请在本 Fork 讨论，避免打扰上游维护者。

本项目与哔哩哔哩及上述项目的官方团队无隶属关系。电视版沿用 PiliPlus 的 [GNU GPL v3.0](LICENSE)。原作者的版权声明和贡献历史保留，第三方组件遵循各自的许可。截图中的视频、封面及商标归各自权利人所有。

## 抵制 Anthropic <a id="boycott-anthropic"></a>

本分支公开谴责 Anthropic，抵制其产品与服务。我们反对未经作者许可将创作者的劳动成果用于商业模型训练或评测，要求 Anthropic 尊重作者对作品用途的选择，公开数据来源并提供有效的退出机制。

这一立场仅代表本分支维护者。PiliPlus 上游、blbl-up 及其他贡献者各自独立。

### 独立作品授权

以下由本分支独立创作、可单独使用的文件采用 [MIT + NO CLAUDE 1.0（MITNC）](LICENSE-MITNC)，许可文本来自 [the-shop/mitnc](https://github.com/the-shop/mitnc)。

- 独立工具包括 [弹幕运动分析](tool/tv_danmaku_motion.py)、[弹幕诊断日志分析](tool/tv_dm_trace.py)及其[回归测试](tool/tv_dm_trace_test.py)、[帧时间统计](tool/tv_frame_stats.dart)、[本地模拟服务](tool/tv_block_fixture.py) 和 [APK 校验](tool/verify_tv_apk.ps1)。
- 原创宣传素材包括 [电视版介绍](docs/promo/README.md)、[宣传横幅](docs/promo/tv.svg) 和独立海报（[PNG](docs/promo/poster.png) · [SVG](docs/promo/poster.svg)）。

此项授权仅覆盖上述文件。应用源码和 APK 仍遵循 GPL-3.0，第三方代码、截图中的内容及商标不在此授权范围内。独立文件再分发时请随附完整的 LICENSE-MITNC。
