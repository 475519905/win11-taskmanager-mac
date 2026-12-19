# 任务管理器 (Win11 风格) for macOS

Windows 11 任务管理器的界面复刻（Fluent Design：Mica 底色、导航栏、命令栏、热力列、性能曲线、右键菜单、对话框、浅色/深色、中/英文），数据全部来自本机 macOS。

## 截图

| CPU（深色） | 内存（浅色） |
|---|---|
| ![CPU](docs/screenshots/cpu.png) | ![内存](docs/screenshots/mem.png) |
| **GPU（深色）** | **磁盘（浅色）** |
| ![GPU](docs/screenshots/gpu.png) | ![磁盘](docs/screenshots/disk.png) |

截图使用系统字体（苹方）；放入 Segoe UI Variable 后与 Win11 字体一致，见下方“字体”。

## 下载

到 [Releases](https://github.com/475519905/win11-taskmanager-mac/releases/latest) 下载 `TaskManager-Win11-macOS-*.zip`，解压后把 `任务管理器.app` 拖进“应用程序”。
支持 macOS 14 及以上，Apple Silicon 和 Intel 通用（GPU/CPU 实时频率和 GPU 功耗只在 Apple Silicon 上有）。

应用没有经过 Apple 公证，第一次打开会被拦截：右键 → 打开，或者在“系统设置 → 隐私与安全性”里点“仍要打开”。也可以在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/任务管理器.app
```

## 运行（从源码）

- 原生 Swift 版（SwiftUI + AppKit，无需 Python，macOS 14+）：运行 `swift/build-app.sh`（需要 Xcode 或命令行工具），会在项目根目录生成 `任务管理器.app`，双击打开（`--universal` 生成 Apple Silicon + Intel 通用版）
- 旧的 Python/pywebview 版仍保留：`任务管理器 (Python).app` 或 `./run.sh`（`./run.sh --serve` 可在浏览器里看）

### 源码结构（swift/Sources/TaskManager）

| 文件 | 内容 |
|---|---|
| `Sys/Procs.swift` | 进程列表（libproc）、CPU 占用、按应用分组、结束任务/效率模式 |
| `Sys/SystemStats.swift` | CPU/内存/磁盘/网络/GPU 采样（host_statistics、IOKit、sysctl、SystemConfiguration）、静态硬件信息、内存带宽规格表 |
| `Sys/IOReport.swift` | GPU 频率/功耗、CPU 各簇实时频率（私有 IOReport 库，无需 root） |
| `Sys/Launchd.swift` | 服务、启动应用（launchctl、LaunchAgents/Daemons、代码签名发布者） |
| `Store.swift` | 状态、设置、采样调度 |
| `UI/*` | Win11 配色/字体/图标、标题栏、导航、命令栏、表格、菜单、对话框、各页面、性能图表 |

## 字体（要和 Win11 一模一样必须做）

Segoe UI Variable 是微软的字体，不能随项目分发。从一台已授权的 Windows 11 电脑的
`C:\Windows\Fonts` 复制下列文件到本项目的 `fonts/` 文件夹即可自动启用：

| 文件 | 用途 |
|---|---|
| `SegUIVar.ttf` | Segoe UI Variable（Win11 界面主字体，必需） |
| `msyh.ttc` | 微软雅黑（中文界面，可选） |

没有这些文件时依次回退到：Selawik（`selawk.ttf`，微软开源的 Segoe 替代字体）→ 苹方。

## 页面与数据来源

| 页面 | macOS 数据 |
|---|---|
| 进程 | libproc；"应用"= 有 Dock 图标的 App（子进程按 .app 包归组），"后台进程"= 当前用户的其他进程，"macOS 进程"= 系统/root 进程 |
| 性能 | CPU/内存/磁盘/网络：host_statistics、IOKit 磁盘统计、sysctl 网卡计数；GPU：ioreg + IOReport（频率、功耗，无需 sudo） |
| 应用历史记录 | 本次运行中各 App 的累计 CPU 时间 |
| 启动应用 | LaunchAgents / LaunchDaemons（启用/禁用 = `launchctl enable/disable`） |
| 用户 / 详细信息 | libproc、utmpx |
| 服务 | `launchctl list`（启动/停止/重新启动） |

## 和 Windows 的差别（macOS 限制）

- 每个进程的 磁盘/网络 速率 macOS 不对普通用户开放，显示 0。
- root 进程的内存需要管理员权限才能读，显示 0 K。
- 效率模式 = `nice 19`；macOS 上普通用户无法把优先级调回去。
- Apple Silicon 不公开 CPU 主频（显示 "—"）；内存速度按 Apple 公布的规格表显示（`app.py` 里的 `MEM_SPEC`，没收录的芯片显示 "—"）。
- 图标是手绘的 Fluent 风格 SVG（Segoe Fluent Icons 同样不可分发）。

## 许可证

[MIT](LICENSE)。Segoe UI Variable / 微软雅黑等微软字体不包含在本项目中，需自行从已授权的 Windows 复制。
