# TV 本地候选包兼容性记录

本页记录 2027 年 1 月 2 日的本地开发方案。公开版本仍为 2.4.3，四份线上清单未修改。候选包也保留 2.4.3 和内部编号 20400003，不能用它触发同版本在线升级。

| 产品 | 包名 | 最低系统 | 本地目标 ABI |
| --- | --- | --- | --- |
| 完整版 | `com.example.piliplus.tv` | Android 7.0 / API 24 | 同一 APK 内含 armeabi-v7a 和 arm64-v8a |
| Legacy | `com.example.piliplus.tv.legacy` | Android 4.0 / API 14 | armeabi-v7a、arm64-v8a、x86、x86_64 |

只有 ARM32 应用环境的 64 位 CPU 仍可用完整版。Android 版本和设备支持的 ABI 分别判断。两款应用分别保存账号、缓存和设置，改装 Legacy 不能继承完整版数据。请保留有数据的原应用。

## x86_64 完整版

最后一个支持 x86_64 的公开完整版是 **2.4.3**。已核对正式 APK 的原生库。保留 [GitHub 下载](https://github.com/ertcm/PiliPlus/releases/download/tv-v2.4.3/PiliPlus-TV-2.4.3.apk) 和 [Gitee 下载](https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v2.4.3/PiliPlus-TV-2.4.3.apk)。

SHA-256 为 `7de8fb2f01dc8718f118a970183255e1f91ee9edb2d91f26837d7142f6c28bde`。设备可继续使用该版。需要维护旧架构时仍能用 Gradle 属性 `-PtvIncludeX64=true` 并指定 `-Ptarget-platform=android-arm,android-arm64,android-x64` 构建。日常完整版构建使用 `-Ptarget-platform=android-arm,android-arm64`，不启用 ABI 拆分。

## 更新清单和首次迁移

- 已发行的完整版客户端忽略扩展字段，不能判断新包 ABI。须保留 `tv.json` 和 `tv-gitee.json` 顶层为 2.4.3 的通用包，保留其原始版本、文件、摘要、大小和镜像。不能用仅含 ARM 的新包覆盖顶层。
- 新客户端也读取可选的 `variants` 数组。每项须独立声明 `package`、`versionCode`、`versionName`、`minSdk`、`abis`、`apk`、`sha256`、`size`、`mirrors` 和 `notes`。后续 ARM 包的 `abis` 为 `["armeabi-v7a","arm64-v8a"]`。同一产品先排除系统或架构不匹配的条目，再选择最高可用版本。相同版本优先通用包。保留旧系统最后适用的记录。
- 由于旧更新器不识别扩展字段，旧 ARM 用户第一次迁移需要在正式发布后手动下载并同签名覆盖安装。另一种过渡办法是另行发布包含新更新器的三架构过渡包，本轮没有发布此包。x86_64 用户继续停留在 2.4.3。
- Legacy 保留单独的 `tv-legacy.json` 和 `tv-legacy-gitee.json`，继续提供四架构通用包。API 14–20 使用 CPU_ABI 和 CPU_ABI2，API 21 起读取 SUPPORTED_ABIS。
- 设置里的默认下载渠道会持久保存。完整版更新页按菜单键切换本次渠道，兼容版在发现新版后选择“本次渠道”。手动选择渠道后失败可重试，自动模式可换源。渠道只影响下载地址，产品、版本与摘要保持不变。安装前仍校验应用标识、签名及版本。
- 单 ABI 试算包不列入发布清单。旧版本与新版本都保留 ExoPlayer 和备用 mpv 的原有分工，Legacy 沿用独立播放器。
