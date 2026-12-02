# 本地验证记录

日期：2026-12-02。执行环境：Windows；Python 3.12.14。

已实测：

- 电脑接收检测器 7 项自动测试通过。输入为人工构造的帧记录，未连接 NDI 源。
- 11 个 Swift 文件通过 tree-sitter Swift 语法解析，无 ERROR 或缺失语法节点。
- 5 个 Info.plist / entitlement / privacy 文件通过 plist 解析。
- Xcode project.pbxproj 通过 OpenStep 解析，120 个对象的文件引用与依赖引用完整。
- scheme XML 通过解析。

本地语法验证工具版本：tree-sitter 0.27.0，tree-sitter-swift 0.7.4，openstep-parser 2.0.3。这些仅用于此次工作目录检查，应用及电脑验收工具不依赖它们。

未验证：

- Xcode 编译与 Apple SDK 的完整类型检查。
- 官方 iOS NDI 库的编译链接、签名和 App Groups 权限配置。
- 真实 NDI 发现、音视频发送、声音同步及网络吞吐。
- 新旧系统整屏共享、旋转、后台持续共享和扩展内存占用。
- 持续 120 fps 的采集、发送与接收。

当前源码包不包含官方 SDK，不包含已签名 IPA。将「目标 120」升级为产品指标之前，应在 Mac 编译并完成 README-中文.md 中的真机与接收端验收。
