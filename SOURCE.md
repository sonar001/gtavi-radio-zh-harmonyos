# 德法六号电台字幕 0.1.4 · 对应源码交付准备

本文记录该版本的源码组成与构建方式。许可及资源的核对事项见文末。

## 源码范围

- ArkTS 页面、音频采集及局域网服务位于 `entry/src/main/ets`。C++20 源码、桥接接口、类型声明与 CMake 工程位于 `entry/src/main/cpp`。
- 应用元数据、图标和资源位于 `AppScope` 与 `entry/src/main/resources`。清单见 `entry/src/main/module.json5`。Hvigor、OHPM 配置及 Python 资源处理脚本随源码提供。
- [第三方声明和改动清单](entry/src/main/resources/rawfile/licenses/THIRD_PARTY_NOTICES.md) 与 [GPLv3 全文](entry/src/main/resources/rawfile/licenses/LICENSE) 一同提供。Veyra 自有程序声明 GPL-3.0-only。当前没有权限代表全部代码及资源权利人统一授予许可。
- 排除个人证书、私钥、构建缓存和安装包。调试签名由构建者自行配置。二进制资源未列入本快照，完整构建需要下列外部输入。公开发布前应核实受许可覆盖的数据、生成工具、接口和安装信息是否全部具备。仅引用上游网址不能替代对受覆盖材料的持续提供。

## 从干净目录构建

使用 Windows x64、DevEco Studio 26.0.1、HarmonyOS SDK 26.0.1.130、Python 3.11 或以上版本及 Studio 附带的 OHPM、Hvigor 和 Native 工具链。默认路径为 `D:\Tools\Huawei\DevEco Studio`，其他路径可修改 `tools/Check-HarmonyEnvironment.ps1` 的 StudioPath。原生目标为 arm64-v8a 与 x86_64。

在有权使用相关输入的前提下，将以下文件放在 `%LOCALAPPDATA%\GTAVI-Harmony\resources`。校验值为当前构建输入的 SHA-256。

| 输入 | 准备方法 | SHA-256 |
| --- | --- | --- |
| [base_packs.zip](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/packs-v1.0.0) | 解压，使 base_packs 下直接包含 radio、music、npc 三个目录 | `be2e6f7664e0bc108a032cc64dbd43ee98b78ce669a952e0a42bd400a98784de` |
| [app-phone-release.apk](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/v1.2.0) 内的 conversations.bin | 取 assets/packs/npc/conversations.bin 放到 base_packs/npc。右栏只校验该 bin | `56b6d555e40d77c2bae29e1f0f9afb58df1c7e37f417ffb1092bba81cbeb2bc2` |
| [police_pack.zip](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/packs-v1.0.0) | 保留压缩文件，置于 resources 根目录 | `abaf4c7a00a527493d84e43d99b2c3a21cbfcda61f1878af184e16807331525f` |

在解压后的工程根目录用 PowerShell 执行 `./tools/Build-Harmony.ps1`。脚本先生成资源，再装依赖并构建 Debug APP。未配置签名时查找 `entry/build/default/outputs/default/entry-default-unsigned.hap` 和 `build/outputs/default/GTAVIRadio-default-unsigned.app`。用 DevEco Studio 打开工程，配置自己的调试签名，即可在已授权设备上运行。请勿公开或索取维护者的私钥。

## 对外分发前

1. Android 原版作者 cuicui-V5 已授权鸿蒙版。按其授权范围使用和分发相关代码，资源包内其他权利人的内容按各自条款处理。对 GPL 覆盖的修改版落实第 5 条要求，保留修改日期、权利和无担保声明，确认适用于整体的许可。不得自行把权属未明部分改标 GPL。
2. 为每个发布版本从准确的发布提交生成源码快照，加入全部必需构建输入、脚本及适用的安装信息。独立解压重建并记录提交、工具链、应用包及源包校验值。核查商店条款与用户的复制、修改、再分发权是否兼容。
3. 若按 GPLv3 第 6(d) 条网络提供源码，在二进制下载处的说明中给出同版源码的明确下载位置，等效访问且不另收费。私有 GitHub 链接不能供公众使用。用未登录浏览器验证下载，维护历史版本与可用性。应用内同步更新仓库提示。
