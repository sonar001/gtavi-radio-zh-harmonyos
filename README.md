# 都市漫游字幕 · HarmonyOS

用鸿蒙手机做第二块字幕屏。玩 GTA VI 时，把手机放在能听到游戏外放的位置，应用会在本机匹配音频，跟随游戏进度显示中文或中英双语字幕。也可以横放手机全屏阅读，或把字幕发送到同一局域网中的浏览器。

这是基于 [cuicui-V5 的 Android 版](https://github.com/cuicui-V5/gtavi-radio-zh-android) 移植的非官方社区项目，与 Rockstar Games、Take-Two Interactive 无官方关联。

**[在华为应用市场下载](https://appgallery.huawei.com/app/detail?id=com.gtaviradio.subtitles&channelId=SHARE&source=appshare)**

## 功能与范围

- **离线识别**支持电台、音乐、NPC 对话和警用电台。识别依赖本地收录的素材，无法为库外语音实时生成翻译。
- **字幕显示**支持手动横屏、自动旋转、字幕回看和时间校准。
- **音频输入**支持麦克风监听外放和导入 WAV 片段。直接采集其他应用的内部播放声音尚未验证。
- **多屏显示**支持局域网网页字幕和 UDP 输出。网页服务没有身份验证，请仅在可信网络使用。

## 项目来源与鸣谢

| 贡献者 | 贡献 |
| --- | --- |
| [cuicui-V5](https://github.com/cuicui-V5/gtavi-radio-zh-android) | Android 原版开发，提供本次移植所依据的 [C++ 识别引擎](https://github.com/cuicui-V5/gtavi-radio-zh-android/tree/daf9fef2344a8ef387abcc2bb41b014eb4e6d1a6/app/src/main/cpp)、资源组织方式和技术文档 |
| [liusihang 与 Veyra 贡献者](https://github.com/liusihang/Veyra-LocalizationPlus) | 上游 GameSub 项目、声学指纹及字幕数据库相关工作 |
| 字幕社区贡献者 | 听译、校对与润色，让游戏中的电台和街头对话有了可读的中文字幕 |
| [sonar001](https://github.com/sonar001) | 鸿蒙版移植与维护，使用 ArkTS 和 ArkUI 实现界面，适配音频采集、C++ 接口、横屏显示和构建流程 |

感谢原作者与字幕社区的积累。上游 [Veyra 授权声明](https://github.com/liusihang/Veyra-LocalizationPlus/blob/HEAD/NOTICE.md) 标明其程序使用 GPL-3.0-only。鸿蒙版已获得 Android 原版作者 cuicui-V5 的授权。资源包内属于其他权利人的内容，按各自的授权条款使用和分发。各组件的许可与声明见文末链接。整个移植版的统一许可尚待确认。

## 隐私与使用说明

[隐私政策](https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2110293416964317632) · [权限说明](entry/src/main/resources/rawfile/policies/permissions.txt) · [用户协议](entry/src/main/resources/rawfile/policies/terms.txt)

隐私政策由华为托管，应用内可从「设置 → 关于」查看相关文档。应用内版本号读取自安装包。使用问题可提交到 [GitHub Issues](https://github.com/sonar001/gtavi-radio-zh-harmonyos/issues) 或发送邮件至 18624603721@163.com。请注明应用版本、系统版本和复现步骤，避免附上录音、设备标识或其他个人信息。

## 首次运行

从华为应用市场安装后打开「都市漫游字幕」。建议预留 70 MB 额外空间用于首次准备辅助数据。下文的设备名和包名供开发调试使用。

用 DevEco Studio 打开本目录。选择 entry 和 GTAVIRadio 模拟器，点击 Debug，或使用 Attach to Process 连接 com.gtaviradio.subtitles。完整包约 2.39 GB，建议模拟器数据盘至少 16 GB。真机安装需要签名描述文件覆盖目标设备。

## 使用

- 首页点击「开始监听」并允许使用麦克风。四库指纹和警用波形直接从安装包读取。开启全部库时，首次会在应用沙箱内准备约 51 MB 的辅助文件。警用指纹按查询解码，字幕按命中分组解压。切到后台自动暂停。
- 点「横屏全屏」锁定横屏，点「退出全屏」回到竖屏。「自动旋转」默认关闭。点一下开启并跟随设备方向，高亮与勾号表示已开启。再点一下关闭，保持当前横屏或竖屏。横屏监听时控件会在 3.5 秒后隐藏，轻触画面可恢复。
- 「设置」可以切换电台、音乐、NPC 和警用库，调整灵敏度、增益、静音阈值、字幕提前量、警用字幕停留时长及配色。诊断显示音量、计算耗时、轨道编号、票数、位置、队列长度、合并和丢块数。
- 「双语」可切换中文，字号可在 20、24、28、32 之间切换。匹配后可回看最近 80 条字幕。
- 「导入 WAV」支持 3–60 秒、8–48 kHz、单声道或双声道 PCM16 WAV。按时间显示多个已匹配片段的字幕，时间以录音起点为零。
- 在可信局域网中，开启「网页字幕」后开始监听，同网设备访问显示的地址。HTTP 和 SSE 使用 18766 端口，网页服务要求 API 20 及以上。UDP 接收端填写私网 IPv4 地址，端口 18765。暂停时关闭输出。服务无需登录，仅共享字幕文本和显示参数。

## 构建

使用 Windows、DevEco Studio 26.0.1、HarmonyOS SDK 26.0.1 和 Python 3.11 或以上版本。若 Studio 安装位置不同，先修改 [环境检查脚本](tools/Check-HarmonyEnvironment.ps1) 中的 StudioPath 默认值。真机调试需在 DevEco Studio 为目标设备配置自己的签名。

仓库仅保存源码和资源处理脚本。构建前请自行准备有权使用的资源，按以下目录放置。

构建资源位于 `%LOCALAPPDATA%\GTAVI-Harmony\resources`。

- 把 [base_packs.zip](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/packs-v1.0.0) 的 radio、music 和 npc 目录解压至 base_packs。
- 从 [Android v1.2.0 手机 APK](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/v1.2.0) 的 assets/packs/npc 提取 conversations.bin 至 base_packs/npc。
- 将同一资源版本的 police_pack.zip 放入 resources 根目录，首次构建时脚本核对 SHA-256 并生成警用资源。

运行 `tools/Build-Harmony.ps1`。APP 位于 `build/outputs/default/`，调试 HAP 位于 `entry/build/default/outputs/default/`。本地签名配置和生成的资源不入库。

## 发布与许可

[第三方声明与修改记录](entry/src/main/resources/rawfile/licenses/THIRD_PARTY_NOTICES.md) · [源码交付与构建核对](SOURCE.md)
