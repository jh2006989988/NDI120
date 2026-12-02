# 官方 NDI iOS SDK

此源码包不捆绑 NDI 二进制。请使用官方 iOS device arm64 SDK，并保留 SDK 的授权文件。

导入后结构：

- include/Processing.NDI.Lib.h 和同目录全部官方头文件
- lib/iPhoneOS/libndi.a：官方 iOS device arm64 静态库

Mac 导入命令：python3 Scripts/import_ndi.py /path/to/official-ndi-sdk

模拟器为明确标记的界面预览；真机缺少 SDK 时构建直接报错。
