都市漫游字幕 · 第三方组件与修改说明

鸿蒙移植与维护：sonar001
修改日期：2026-12-21
版本：0.1.9（邀请测试版）
项目地址：https://github.com/sonar001/gtavi-radio-zh-harmonyos

一、Android 原版

cuicui-V5 / gtavi-radio-zh-android
https://github.com/cuicui-V5/gtavi-radio-zh-android/tree/daf9fef2344a8ef387abcc2bb41b014eb4e6d1a6/app/src/main/cpp

鸿蒙版的 entry/src/main/cpp/core 来自上述版本。保留了音频指纹提取、索引、降噪、对话识别、重采样与轨道跟踪代码。sonar001 于 2026-12-16 修改了 police_matcher.cpp、police_matcher.hpp、recognition_session.cpp 和 recognition_session.hpp，适配警用资源读取和识别会话。另实现了鸿蒙端音频输入、N-API 桥接、ArkUI 页面、局域网字幕和资源准备脚本。

2026-12-21 更新了指纹索引映射与差值解码、警用波形读取和时间定位、识别会话调度、短句展示与多段录音处理。

鸿蒙版已获 Android 原作者 cuicui-V5 授权。感谢 cuicui-V5 提供源码及开发资料。相关代码按原作者授予的范围使用，各组件另有许可声明的，适用相应条款。

二、Veyra / GameSub

Copyright (c) 2026 Likely7 and Veyra contributors
https://github.com/liusihang/Veyra-LocalizationPlus

感谢 Richard Lew（liusihang）、zeke-chin 和 Veyra 贡献者。GameSub 为指纹、轨道跟踪及字幕数据库相关工作的上游。Veyra 声明其程序适用 GNU GPL 第 3 版（GPL-3.0-only）。适用部分保留原许可与无担保声明。完整许可见 LICENSE，附加许可及范围见 NOTICE.md。许可文件取自提交 297171f6d3b917ef0fc73f7d691077d94423e12d，该提交用于核对声明，不代表所有资源均来自同一提交。

三、音频指纹

audfprint · MIT
Copyright (c) 2014-5 Dan Ellis, Columbia University, and Google.
https://github.com/dpwe/audfprint

GameSub 的 landmark 和 STFT 实现借鉴并改编了 audfprint。经 Android 版移植的相关实现见 audfprint_extractor。许可全文及无担保条款见 LICENSE-audfprint。

四、运行库与系统接口

LLVM Project · libc++ / libc++abi
https://llvm.org/

安装包在 arm64-v8a 与 x86_64 下随附 HarmonyOS SDK 提供的 libc++_shared.so。LLVM 项目采用附带 LLVM 例外的 Apache 2.0 许可。LLVM-NOTICE.txt 保留本次 SDK 的原始声明，包含历史许可和其他组件的独立条款，列入声明的工具并非都随应用分发。

zlib · Jean-loup Gailly、Mark Adler
https://zlib.net/
通过系统库 z 解压数据。上游许可见 zlib.txt。

OpenHarmony N-API · Apache License 2.0
https://github.com/openharmony/arkui_napi
通过系统提供的 libace_napi.z.so 连接 ArkTS 与 C++。上游许可见 Apache-2.0.txt。

五、字幕与资源

感谢 GTAVI-Radio-ZH、Veyra 及参与听译、校对和润色的贡献者。
https://github.com/liusihang/GTAVI-Radio-ZH

内置索引、波形模板、歌词和译文等内容的权利须分别核实。软件许可不能代替这些内容的授权。本项目与 Rockstar Games、Take-Two Interactive 无官方关联。
