# NDI120 · iOS 屏幕发送开发工程

交付状态：源码工程，目标 120 fps；尚未通过 Mac Xcode 编译、真机运行及真实 NDI 网络传输验收。本包不是已签名 IPA。

假设：将 iPhone / iPad 的整屏画面发送给电脑端 NDI 接收器。
假设：默认目标 120 fps、长边 1280 像素、发送设备播放声音、关闭麦克风。
假设：设备系统 iOS / iPadOS 17+；完整工程在 Mac 上使用 Xcode 27+ 编译。

## 120 帧的实际含义

目标设置仅控制发送节奏上限及 NDI 标称帧率。屏幕显示 120 Hz、采集系统交付 120 个真实画面、网络接收 120 帧，是三个不同的指标。

- iOS 27+：采用 Apple 新增的 ScreenCaptureKit 系统共享选择器。
- iOS 17–26：采用 ReplayKit Broadcast Upload Extension 共享整屏。
- Apple 当前文档里的 SCStreamConfiguration.minimumFrameInterval、pixelFormat、queueDepth、showsCursor、preservesAspectRatio、scalesToFit 仅列出 Mac 平台。本工程没有在 iOS 调用这些接口。
- 两条 iOS 采集路径都不承诺交付 120 fps。实际每次采集回调和 NDI 提交均独立计数；只收到 60 帧时，界面显示实际速度。
- 不通过重复画面把 60 帧凑成 120 帧。不使用私有接口、隐藏录屏入口或绕过系统共享确认。
- 整屏稳定 120 fps 当前标记为「未验证」，应先通过下面的真机验收，再决定是否把它作为产品承诺。

## 工程已经实现的内容

1. 中文 SwiftUI 界面：源名称、30 / 60 / 120 档位、分辨率上限、设备播放声音开关。
2. 新系统 ScreenCaptureKit，旧系统 ReplayKit 扩展；两者共用发送管线。
3. 官方 NDI C API 的 Objective-C++ 桥接；同步视频发送，避免异步读取已经释放的像素缓冲。
4. Core Image SDR 转换为 BGRA，屏幕比例缩放；旧系统读取 ReplayKit 旋转附件。
5. 最多三个自有输出像素缓冲，不自行排队保存捕获样本；所有音视频提交与停止操作串行保护。
6. 本机采集回调帧率、NDI 提交帧率、连接数量、主动跳过帧数、NDI 调用耗时和温度状态。
7. 全屏动态色条、移动竖线、递增显示帧号；支持 ProMotion 的设备请求较高显示刷新率。
8. 每个 NDI 视频帧附带独立提交序号与源时间戳，配套电脑端接收检测工具。
9. App Intent「准备 120 帧投屏」：保存目标并打开应用；用户随后在系统面板确认共享。

范围：此版本为发送端。接收端使用电脑上的 NDI 工具或随附检测器；未实现手机接收 NDI、NDI HX 编码、触控回传及麦克风混音。

## 依赖

| 项目 | 要求 |
| --- | --- |
| 构建机器 | 能运行 Xcode 27+ 的 Mac |
| 编译器 | Xcode 自带 Swift，以 Swift 5 语言模式编译；Objective-C++ 使用 C++17 |
| 设备 | iOS / iPadOS 17+ 真机；120 Hz 设备用于高帧率显示测试 |
| NDI | 官方 iOS device arm64 SDK，头文件与静态库使用同一版本；实际 SDK 版本需记录在验收表 |
| 签名 | 配置可启用 App Groups 的 Apple 开发团队；App 与 Broadcast 使用同一组 |
| 配置脚本 | Python 3.9+，仅使用标准库 |
| 电脑接收检测器 | 64 位 Python 3.10+ 和官方 64 位 NDI Runtime，标准库，无 pip 依赖 |
| 网络 | 同一可互通局域网；首次高帧率验收优先有线网络 |

源码包未包含第三方 NDI 二进制或你的签名证书。所选 SDK 的可发布条件、依赖库及二进制隐私声明以该 SDK 自带文档为准。

## 在 Mac 上打开工程

把整个 NDI120-iOS 目录复制到 Mac，进入该目录。

工程已经生成，直接打开：

~~~sh
open NDI120.xcodeproj
~~~

可先不安装 NDI SDK，用模拟器看界面。模拟器始终明确显示「界面预览构建」，不模拟成功投屏：

~~~sh
sh Scripts/build.sh preview
~~~

这里尚未执行上述 Mac 构建命令；Windows 上的 Swift 语法检查不等价于 Xcode 类型检查。

## 导入官方 NDI SDK

下载并解压官方包含 iOS device arm64 库的 SDK，然后运行：

~~~sh
python3 Scripts/import_ndi.py ~/Downloads/NDI-SDK
~~~

SDK 的解压目录名称不同，只需替换最后一个路径。若解压包包含多个 SDK 头文件目录，把路径指向其中 iOS 那组公共头文件和库所在的上级目录。

检测到多个静态库时，可明确指定官方 iOS device 库：

~~~sh
python3 Scripts/import_ndi.py ~/Downloads/NDI-SDK --library ~/Downloads/NDI-SDK/lib/iOS/libndi.a
~~~

导入器使用 Xcode 工具检查 arm64 架构与 Mach-O iOS device 平台，避免把 macOS / Simulator 库误当真机库。若你的 SDK 布局或库名称不同，替换为实际路径。

导入位置：

~~~text
Vendor/NDI/include/Processing.NDI.Lib.h
Vendor/NDI/include/其余官方头文件
Vendor/NDI/lib/iPhoneOS/libndi.a
~~~

设备版缺少这些文件时，构建明确报错，不产出假发送器。若所选 SDK 版本额外要求系统框架，按 SDK 的 iOS 示例补齐；此项待 Mac 链接验收。

## 配置签名并安装到 iPhone

编辑 Config/Local.xcconfig，填写你的独立 Bundle ID 和 10 位 Team ID。也可以使用下面的配置脚本；示例标识需要换成你的实际值：

~~~sh
python3 Scripts/configure.py --bundle-id com.yourcompany.NDI120 --team-id ABCDE12345
~~~

脚本先为原配置生成带时间戳的 .bak 文件。两个目标共用 group.com.yourcompany.NDI120。

在 Xcode 中：

1. 选择 NDI120 和 Broadcast 两个 target，在 Signing & Capabilities 中选择同一个开发团队。
2. 确认两个 target 的 App Groups 均包含 Config/Local.xcconfig 中的 NDI_APP_GROUP。
3. 选择真实 iPhone 或 iPad，运行 NDI120 scheme。
4. 首次本地网络访问时允许连接。
5. iOS 27+ 在系统共享选择器里选择整屏共享；旧系统点击界面中可见的系统录屏按钮，选择 NDI120 Broadcast，再开始直播。
6. 打开电脑的 NDI 接收器，选择名称包含 NDI120 的源。

可先做设备构建：

~~~sh
sh Scripts/build.sh device
~~~

本工程保持系统共享提示与确认流程。旧系统停止广播请使用系统录屏面板；新系统可以点应用里的结束共享。

## 验收真实帧率

先在支持高刷新率的设备打开动态测试图。观察显示计数器和竖线运动，同时记录手机的「采集回调」和「NDI 提交」。

接收电脑运行随附的检测程序：

~~~sh
python Tools/receive_probe.py --source NDI120 --seconds 60 --output receive-120.csv
~~~

Windows 用 python；Mac 可用 python3。Runtime 未自动找到时用 --dll 指定真实库，例如：

~~~powershell
python Tools/receive_probe.py --source NDI120 --seconds 60 --dll "C:\Program Files\NDI\NDI 6 Tools\Runtime\Processing.NDI.Lib.x64.dll" --output receive-120.csv
~~~

如果你的 Runtime 安装目录不同，换成实际路径。

工具先预热 5 秒，再计数 60 秒，输出 receive-120.csv 和 receive-120.json。它不会用流头声明的 120 来计算实际帧率。

PASS 的当前标准：

- 60 秒平均实收与源时间戳帧率均至少 114 fps，即目标的 95%。
- 每个收到的帧具有独立 PTS 与本工程的独立提交序号。
- 未发生提交序号回退或重复。

另外检查 min_full_second_frames 和 submission_sequence_gaps，识别卡顿与缺帧。平均值达标不代表每一秒都持续 120；应将完整 JSON / CSV 与设备型号、系统版本、NDI SDK 版本、分辨率及网络方式一起留档。

帧元数据可以验证独立提交和接收次数，仍需看动态测试图递增计数器来检查画面更新。分辨率上限保持屏幕比例，竖屏通常不是标准 1280×720。

检测退出码：0 达标，2 未达到当前标准，1 为运行环境或连接错误。缺少 NDI120 帧元数据的其他发送器会标记为未通过该专用验收。

## 检查和调试

当前 Windows 环境已执行的项目检查见 VALIDATION.json 和 VALIDATION-中文.md。

电脑检测器的自动测试：

~~~sh
python -m unittest discover -s Tools -p 'test_*.py' -v
~~~

Swift 单元测试需在 Mac 运行。先查模拟器标识，再选择一个现有模拟器：

~~~sh
xcrun simctl list devices available
sh Scripts/build.sh test 'platform=iOS Simulator,id=你的模拟器UDID'
~~~

调整源码文件列表后可重新生成 Xcode 工程：

~~~sh
python3 Scripts/generate_project.py
~~~

核心实现位置：

| 内容 | 文件 |
| --- | --- |
| 参数与帧率节流 | Shared/StreamConfiguration.swift |
| 像素转换、音视频发送调度、统计 | Shared/VideoPipeline.swift |
| 新系统共享 | App/ScreenCaptureSession.swift |
| 旧系统共享 | Broadcast/SampleHandler.swift |
| NDI C API 桥接 | Native/NDIBridge.mm |
| 中文控制页 | App/ContentView.swift |
| 动态帧号测试图 | App/TestPatternView.swift |
| 电脑实际接收检测 | Tools/receive_probe.py |

## 常见定位

| 现象 | 先检查 |
| --- | --- |
| Xcode 找不到 ScreenCaptureKit 的 iOS 类型 | Xcode / iOS SDK 是否为 27+ |
| 真机构建提示缺少 NDI | Vendor/NDI 的官方设备头文件和静态库是否导入 |
| 签名或共享目录报错 | 两个 target 的 Team、Bundle ID 和 App Group |
| 电脑找不到源 | 本地网络权限、相同局域网、接收端防火墙和源名称 |
| 连接存在但采集只有约 60 fps | 当前系统采集回调、显示内容、设备与电量状态；目标设置不补帧 |
| 采集快但提交慢 | NDI 调用耗时、温度、分辨率、所选 SDK 在设备上的性能 |
| 提交快但电脑实收慢 | 网络链路、接收器解码负载、检测 CSV 的提交序号缺口 |
| 切出应用后新系统共享停止 | 核对 UIBackgroundModes 的 screen-capture 与系统共享选择结果 |
| 旧系统扩展退出 | Xcode 设备日志、扩展内存占用，优先用长边 1280 验证 |

## 备份与还原

本次交付创建全新目录，没有改动既有项目。

configure.py 会先备份 Local.xcconfig；导入器发现已有 SDK 时备份到 work/backups/NDI-时间戳。

还原签名配置时，将对应 .bak 拷回 Config/Local.xcconfig。还原 SDK 时先把当前 Vendor/NDI 改名保留，再将对应备份复制为 Vendor/NDI。

## 官方依据（核对日期 2026-12-02）

~~~text
NDI 平台支持：
https://docs.ndi.video/all/developing-with-ndi/sdk/platform-considerations
NDI 发送接口与同步调用：
https://docs.ndi.video/all/developing-with-ndi/sdk/ndi-send
NDI 官方 SDK：
https://ndi.video/for-developers/ndi-sdk/
Apple iOS 屏幕采集：
https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios
Apple minimumFrameInterval（平台列表仅 Mac）：
https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/minimumframeinterval
Apple ScreenCaptureKit 配置：
https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration
Apple ReplayKit broadcast（iOS 27 弃用，旧系统兼容路径）：
https://developer.apple.com/documentation/replaykit/rpbroadcastsamplehandler
~~~
