# OnlySwitch Local

**简体中文** · [English](README.en.md) · [Deutsch](README.de.md)

OnlySwitch Local 是基于 [OnlySwitch](https://github.com/jacklandrin/OnlySwitch) 的 macOS 菜单栏工具，将常用开关、电台、音频和系统工具放在一个可自定义的入口。Local 版使用独立的应用身份和数据，并在上游功能的基础上加入个人维护的改进。

[下载 Local 版](https://github.com/hoogrey/OnlySwitch/releases/latest) · [版本记录](https://github.com/hoogrey/OnlySwitch/releases) · [本地构建说明](doc/local-build.md)

## Local 版特色

### 自定义控制面板

Only Control 的控制页面支持添加、移除、排列和调整模块大小，并保存布局。可以把常用开关、快捷指令、音量、亮度、媒体播放与系统状态放在一起。该页面基于上游实现，Local 版进一步调整了混合尺寸卡片、CPU/GPU 与多磁盘显示，以及面板前置和菜单栏点击行为。

![OnlySwitch Local 自定义控制面板](doc/images/local/controls.png)

*Local 3.9.0 实机截图，Tailscale 网络地址已遮挡。*

### 电台与音频

在菜单栏列表或 Only Control 的电台标签页中播放、切换收藏电台并调节音量；播放中断或结束后会自动尝试重连。可开启随实际音频频谱变化的底部光晕。Local 版协调电台和 Apple Music 的播放会话，电台与背景音的启用设置也相互独立。电台功能需要网络连接。

![OnlySwitch Local 电台页面](doc/images/local/radio.png)

### Tailscale 与程序坞预览

- **Tailscale**：从图形界面启动时使用 CLI 模式调用官方客户端；连接后可以复制当前 Mac 的 Tailscale 地址，复制操作不会切换 VPN。使用前请安装并配置 Tailscale 官方客户端。
- **程序坞预览**：将指针移到 Dock 应用上查看窗口缩略图并选择窗口，支持调整预览宽度。Local 版改进了跨空间窗口识别和透明截图处理；实际可用性取决于权限和窗口状态。

### 权限与启动

「功能与权限」页面显示屏幕清洁和程序坞预览相关的辅助功能、屏幕录制权限状态，并提供系统设置入口。页面读取的是系统报告的状态，无法代替授权，也不能保证功能在所有情况下可用。蓝牙设备查询会等待蓝牙就绪，以减少启动时的阻塞。

3.9.2 修复了软件调暗在切换桌面或全屏时短暂失效的问题（#240），也修复了屏幕清洁时将指针移回左上角后 × 无法重新显示的问题。更新后首次启动时，Local 会自动检查权限，并在面板里显示可关闭的提示。点击提示可查看受影响的功能并前往系统设置重新授权。检查不会申请权限。

隐藏菜单栏图标在 macOS 27 及以上使用系统原生机制，首次折叠需要辅助功能权限。该集成依赖私有 API，可能因系统更新失效；未授权或不可用时，菜单栏保持不变。启用期间，macOS 也会隐藏“正在播放”等部分系统图标，OnlySwitch 无法单独豁免。

![OnlySwitch Local 功能与权限页面](doc/images/local/permissions.png)

## 其他功能

Local 版也包含来自上游的常用功能，具体可在应用设置中选择和配置：

| 功能 | 用途 |
| --- | --- |
| 系统开关与自动化 | 调整常用系统设置，运行快捷指令、Evolution 和定时任务 |
| 音量混合器 | 分别控制应用音量；macOS 14.4 及以上支持每应用均衡器 |
| 显示器与系统监视 | 调整支持的显示器亮度，查看系统状态 |
| 隐藏刘海 | 使用黑色覆盖条隐藏刘海，不改写壁纸；退出应用后覆盖条消失 |
| 截屏与录屏 | 收集、查看截图和录屏，并编辑截图 |
| 浏览器与工具 | 打开收藏网页，使用应用卸载器、Xcode 清理等工具 |

不同功能可能需要系统权限、外部应用或网络服务。Local 包不包含 Only Widget，也不提供依赖特权辅助程序的功能。

## 安装和更新

当前版本：**3.9.2（Build 336）**。发布包支持 **macOS 14 或更高版本**，包含 Apple silicon 和 Intel 架构。

1. 打开 [Local 最新发布页](https://github.com/hoogrey/OnlySwitch/releases/latest)，在 Assets 中下载 DMG 或 ZIP；同页提供 `SHA256SUMS.txt`。
2. 将 **Only Switch Local.app** 拖入「应用程序」，然后启动。它可以与官方版并存。
3. 点击菜单栏图标打开面板，在设置中选择开关和标签页，并按需要授予功能所需权限。

应用内检查的是本仓库的稳定版发布；发现更新后可打开发布页，下载并手动安装。更新时先退出应用，再替换「应用程序」中的 Local 版。从 3.9.2 起，发布包使用固定的自签名证书，未经过 Apple 公证。首次从旧版升级时可能需要重新授权。后续版本沿用同一签名身份，权限是否保留仍由 macOS 决定。无需安装证书。

![OnlySwitch Local 关于页面](doc/images/local/about.png)

*本机 Local 版关于页面，显示应用名称和构建号。*

## 数据与迁移

Local 版使用独立的 `local.OnlySwitch` 应用标识、`onlyswitch-local` URL scheme，以及独立设置、钥匙串服务和应用数据。数据库位于 `~/Library/Application Support/OnlySwitchLocal/onlyswitch.sqlite`。官方版的数据不会自动迁移。

可以从官方版的「设置 → 通用 → 备份」导出受支持的设置，再导入 Local 版；提供单独备份功能的项目可分别迁移。外部账户需要重新登录。更多细节见[本地构建与迁移说明](doc/local-build.md)。

## 从源码构建

在 Apple silicon Mac 上安装项目所需版本的 Xcode 和 Python 3.9 或以上版本，然后在仓库根目录运行：

```sh
Scripts/build-local-onlyswitch.sh --ad-hoc
```

此命令生成临时签名的自用版 `build/local/Only Switch Local.app`。维护者打包时省略 `--ad-hoc`，脚本会校验固定的发布证书。详见[本地构建说明](doc/local-build.md)。

## 项目与许可

本仓库的 `main` 维护 OnlySwitch Local，并按需吸收上游更新。感谢 [jacklandrin 的 OnlySwitch](https://github.com/jacklandrin/OnlySwitch) 及其贡献者。项目按 [MIT License](LICENSE) 发布，原始版权声明保留在许可证中。
