# MenuTools

[English](README.en.md) | 简体中文

一个常驻 macOS 菜单栏的轻量系统工具集，采用 macOS 26 原生 **Liquid Glass（液态玻璃）** 设计，自动适配深色 / 浅色模式。

![platform](https://img.shields.io/badge/platform-macOS%2026%2B-blue)
![swift](https://img.shields.io/badge/Swift-6-orange)
![license](https://img.shields.io/badge/license-AGPL--3.0-blue)

## ✨ 功能

### 快捷操作
| 功能 | 说明 |
|---|---|
| 🖥 终端打开 Finder 路径 | 一键在终端中打开当前 Finder 最前窗口的目录，支持 Terminal / iTerm2 / Warp / Ghostty / kitty / Alacritty |
| 🌗 深浅色切换 | 一键切换系统外观，面板实时跟随系统主题 |

### 快捷操作中心
| 功能 | 说明 |
|---|---|
| 🔒 锁定屏幕 | 立即锁定当前用户会话 |
| 🗑 清空废纸篓 | 通过 Finder 清空废纸篓 |
| 🔄 重启 Finder | 重启 Finder 以恢复异常状态 |
| 🌐 刷新 DNS | 刷新本机 DNS 缓存并重启 mDNSResponder |
| ⚙️ 系统设置 | 打开 macOS 系统设置 |
| 📷 截屏到剪贴板 | 截取当前屏幕并直接复制到剪贴板 |

### 截图与标注
| 功能 | 说明 |
|---|---|
| 🖼 全屏/窗口截图 | 支持全屏、当前前台窗口和自定义区域截图，可绑定独立全局快捷键 |
| 🧭 重复上次区域 | 保存最近一次自定义选区，后续一键重复截取 |
| 📜 长截图 | 手动滚动并实时采集稳定画面，按快捷键结束后自动拼接 |
| ✏️ 截图标注 | 支持画笔、箭头、形状、高亮、马赛克和文字标注 |

### 音频
| 功能 | 说明 |
|---|---|
| 🔊 系统主音量 | 调节默认输出设备音量并与系统静音同步；可设音量上限，连接耳机时自动限幅 |
| 🎚 单 App 音量 | 对正在发声的 App 独立调节 0–150%（开启增强），互不影响；静音会记住上次非零值 |
| 🎛 每 App EQ | 9 段均衡器（±12dB）、10 个内置预设，以及可跨 App 复用的自定义曲线预设库 |
| ↔️ 平衡与单声道 | 每个 App 可单独做左右平衡（居中不衰减）与多声道下混；内置左右/双声道测试音用于确认音箱接线 |
| 🎧 输出设备 | 每个 App 可单独指定输出设备，并按设备分别记忆主音量 |
| 💾 预设与记忆 | 按主 App Bundle ID 保存音量（Helper 进程合并到主 App）；预设连 EQ、输出设备、分组、收藏与声道设置一起保存与恢复 |
| 🔄 预设同步 | 通过共享文件夹里的口令加密文件把预设、自动化规则与自定义 EQ 同步到其他 Mac；删除会同步传播 |
| 🤖 自动化 | 按输出设备 / 时间段 / 专注模式 / 前台 App / Wi-Fi 名称自动套用预设，可撤销最近一次 |
| 👥 会议压低 | 检测到会议音频时自动压低其他 App，结束后恢复 |
| 🎙 输入音量 | 麦克风音量与静音、实时电平，以及会议前音频自检 |
| 🧭 会话管理 | 搜索、分组（浏览器/会议/游戏/其他）、排序、收藏，按当前列表批量静音或恢复；分组音量推子可整组调整或静音 |
| ⌨️ 快捷键与 HUD | 呼出面板、主音量 ±、系统静音；音量 HUD，以及菜单栏显示主音量或音量最高的 App |
| 🩺 诊断 | 采样耗时、路由失败原因与 DRM / Process Tap 兼容性提示，可一键复制报告 |

### 效率工具
| 功能 | 说明 |
|---|---|
| 🚀 App 快速启动器 | 搜索并启动已安装 App，支持收藏和最近使用排序 |
| ✍️ 文本操作 | 在功能中心启用后，选中文字自动显示操作栏，或通过自定义快捷键打开；支持文本转换、搜索、脚本和复用现有 AI 配置，结果可预览、复制或替换。首次安装默认关闭，需辅助功能权限。 |
| 🧩 配置场景 | 工作、演示、夜间三种预设，可手动一键应用 |
| 🪟 窗口管理 | 60 种布局（含跨桌面与左右显示器移动）、边缘吸附与落点预览（含触觉反馈与生长动画）、可选的精细吸附区域、吸附区域动作可自定义、连按同族循环、连按半屏跨显示器、拖出已吸附窗口恢复原尺寸、固定尺寸预设（可绑全局快捷键、快速面板一键套用）、支持按窗口标题过滤与「只作用于首个（主）窗口」的应用规则、多窗口排列、按应用尺寸记忆，以及 `menutools://` 链接触发 |
| 🌙 专注模式 | 快速切换系统 Focus 状态，并可打开系统专注模式设置 |
| ⌨️ 场景快捷键 | 为工作、演示、夜间场景录制全局快捷键并触发场景 |

### 菜单栏图标整理（macOS 27）
| 功能 | 说明 |
|---|---|
| 🙈 按 App 隐藏 | macOS 27 的隐藏粒度是一个 App 的全部图标：把不常用的应用设为「隐藏」或「始终隐藏」 |
| 👁 一键显示 | 面板卡片、可选的菜单栏开关图标、悬停菜单栏空白处、`⌃⌥⌘B` 或 `menutools://menu-bar?action=toggle` 都能临时展开 |
| ⏱ 自动重新隐藏 | 5/10/30 秒后自动收回；菜单正展开或指针还在菜单栏时顺延 |
| 🧰 两种隐藏方式 | 优先使用系统「在菜单栏中显示」开关（需要完整磁盘访问）；否则退回私有隐藏断言，并自动转发时钟/电量/Wi‑Fi 的点击 |
| 🩺 生效自检 | 断言「调用成功但系统不采纳」时（例如自签名构建）会明确提示改用原生开关或 Developer ID 签名 |

### Finder 右键菜单

在设置中启用 Finder 扩展后，右键菜单的 MenuTools 子菜单会按当前选择显示可用操作。扩展在系统设置里管理：设置页的「Finder 右键菜单」和「健康检查」都提供「管理扩展」按钮，直接打开系统的扩展管理界面（macOS 26/27 会将此入口显示为“文件提供程序”）。

扩展状态分为**已启用 / 已在系统中注册 / 未启用 / 等待系统确认**：公开 API 在部分系统版本上会暂时返回未启用，此时会再核对系统插件注册记录，避免把已注册的扩展误报为未启用。切换开关后回到该页点「刷新」重新判定。

- 新建文件和文件夹：输入名称、自动处理重名，创建后选中；模板支持自定义内容及增删改排序。
- 常用应用与目录：打开文件或目录，多选复制 / 移动到收藏目录；冲突可保留两者或跳过。
- 剪贴板保存：文本保存为 TXT / Markdown，图片保存为 PNG。
- 路径与校验：复制无扩展名文件名、当前目录 / Git 根目录相对路径、Markdown 链接；计算和比对 SHA-256。
- 下载隔离：单选 `.app`、`.pkg` 或 `.dmg` 时可移除下载隔离标记，每次都需确认。此操作会跳过该下载项的首次安全检查，不能修复真正损坏或被篡改的文件。
- 右键菜单中的“复制”统一收纳文件名和路径复制；“在终端打开”可选择已安装的终端，也可沿用通用设置中的默认终端。
- 文件内容与目录：文本或图片内容可直接复制；目录支持列表、树形、Markdown 和 JSON，可设置递归深度、隐藏文件和忽略规则。
- 文件信息：可复制大小、类型、创建 / 修改时间、权限、图片尺寸和媒体时长，支持纯文本、Markdown 与 JSON。
- 批量重命名：支持正则替换、自动序号、日期前缀和扩展名转换，执行前显示完整预览，并可通过“撤销最近操作”恢复。
- 最近操作可撤销；常用应用可按文本、代码、图片、PDF、音视频、压缩包、文件夹等类型筛选；模板除日期、时间、目录和项目名外，还支持 UUID、剪贴板文本和创建时输入的变量。
- 设置支持菜单开关与排序，模板、应用、目录一并纳入设置备份。

右键操作的实现与排查步骤见 [开发者指南](docs/ops-guide.md)。

## 📖 使用指南

### Finder 右键菜单使用指南

#### 基本流程
1. 在设置中启用「右键菜单」模块（Settings → 右键菜单）
2. 在 Finder 中选中文件/文件夹，右键点击 → **MenuTools** 子菜单
3. 选择需要的操作；如果某些项不可用，可能是当前类型不支持

#### 错误日志查看
- 当操作失败时会自动显示错误提示
- 持久化日志位于当前配置目录的 `MenuTools/operations.log`；自签名安装通常是 `~/Library/Application Support/MenuTools/operations.log`，可用健康检查页的「查看日志」打开实际目录
- 可通过健康检查页面的「查看日志」按钮快速打开目录

#### 性能监控
- 菜单构建慢操作会自动写入 `PERF` 级别日志
- >100ms 的阶段会触发告警，便于诊断卡顿原因
- 日志示例：`[2026-09-18T10:03:49Z] PERF: ⚡ Menu build slow phase: nodes_build took 125ms`

#### 健康检查页面
在设置中找到「健康检查」Tab，查看以下状态：
- **Finder Extension Status**: Finder 扩展是否可用。区分「已启用」「已在系统中注册」「未启用」「等待系统确认」四种结果，公开 API 未确认时会回退核对系统插件注册记录
- **App Group Access**: App Group 访问是否正常
- **Automation Permission**: 自动化权限状态（需要时才可使用部分功能）
- **Operation Logs**: 日志文件是否存在

点击「管理扩展」直接打开系统的 Finder 扩展管理界面；切换开关后回到本页点「刷新」即可重新判定扩展状态。

### 批量重命名使用技巧
1. **正则替换**: 适用于复杂文件名模式，例如：`IMG.*\.jpg` → `Photo_$1.jpg`
2. **序列号**: 从 1 开始或自定义起始数字，自动补零（如 001, 002...）
3. **日期前缀**: 根据当前时间添加 YYYYMMDD_HHMMSS 格式的日期
4. **扩展名转换**: 统一修改文件后缀（如 `.txt` → `.md`）

执行前会显示预览，确认后批量生效，支持「撤销最近操作」恢复。

### 文件信息复制场景
- **图片**: 可复制 EXIF 元数据（相机型号、镜头、ISO、光圈、曝光、焦距等）
- **音频**: 采样率、声道数、比特率
- **视频**: 时长、分辨率
- **通用**: 大小、创建/修改时间、权限、卷标

建议输出格式选择 Markdown，可直接粘贴到文档或 Notion 中。

### 系统开关（六钮玻璃开关带）
| 开关 | 说明 |
|---|---|
| 🔒 防止锁屏 | IOKit 电源断言阻止屏幕休眠，开启时图标持续脉冲提示 |
| 👁 显示隐藏文件 | 切换 Finder 隐藏文件可见性（自动重启 Finder） |
| 🔇 静音 | 系统输出静音开关 |
| 📥 隐藏程序坞 | 程序坞自动隐藏，即时生效 |
| 📤 隐藏菜单栏 | 菜单栏自动隐藏，即时生效 |
| 🌅 夜览 | Night Shift 开关，与控制中心完全同步 |

### 信息与清理
| 功能 | 说明 |
|---|---|
| 🎧 蓝牙设备电量 | AirPods（左耳/右耳/充电盒分量）、罗技等 BLE 键鼠、索尼等经典蓝牙耳机，多设备列表实时显示 |
| 🔨 清理 DerivedData | 显示 Xcode DerivedData 占用容量，一键清理并统计释放空间 |
| 📋 清理剪贴板 | 显示当前剪贴板项数，一键清空，并区分「已清空」和「本来就是空的」 |
| 🕘 剪贴板历史 | 保存文本、富文本、图片、链接和文件（含 PDF），支持搜索、分类/来源/时间筛选、固定、批量置顶与敏感标记、纯文本粘贴与直接粘贴 |
| 🗂 剪贴板整理 | 顺序粘贴队列、文本转换（大小写、合并行、URL 编解码、JSON 格式化）、常用片段模板（`{{date}}`、`{{clipboard}}` 等）和图片 OCR/二维码识别 |
| 🔐 剪贴板隐私 | 暂停记录、按 App 排除、按 Bundle ID 覆盖记录与保留策略；自动拦截密码、验证码、银行卡和自定义关键词并限时过期 |
| 🗄 剪贴板管理 | 按数量、保留天数和占用空间自动清理，支持口令加密归档导入导出（`.mtclip`）和共享文件夹同步置顶内容与常用片段（可设间隔自动同步，口令存钥匙串，显示上次同步时间与失败原因） |
| ⌨️ 剪贴板快捷键 | 全局快捷键呼出剪贴板面板，注册冲突时自动降级为备用监听 |
| 📊 系统监控 | 显示 CPU、内存压力、磁盘可用空间和网络速率 |
| 📶 网络监控 | 按 App 显示实时上下行、连接明细和 30 天历史；支持网卡/协议筛选、额度提醒、脱敏导出与数据清除 |
| ⬇️ 检查更新 | 应用内检查新版本，发现更新可直接跳转下载 |

### 系统信息
| 功能 | 说明 |
|---|---|
| 🌐 网络状态 | 显示连接状态、本机 IP、VPN 状态；有权限读取时显示 Wi-Fi 名称，否则显示接口名。公网 IP 和延迟支持按需查询 |
| 🔋 电池健康 | 显示内置电池健康度、循环次数、当前电量和充电状态；无数据时静默降级 |
| 🖥 显示器工具 | 显示内置/外接显示器、分辨率和刷新率，可切换系统支持的显示模式 |
| 💾 存储分析 | 概览磁盘占用，分析 DerivedData、缓存、日志、下载目录与 Xcode Archives / iOS Device Support / Core Simulator 等开发者文件；设置页提供清理建议、大文件列表与勾选式清理，扫描可看进度并取消 |

### 个性化
- 8 款可切换的菜单栏图标（SF Symbols），即点即换
- 液态玻璃 UI：`GlassEffectContainer` + 彩色 tint 玻璃磁贴 + 玻璃形变过渡
- 动画：区块错峰入场、SF Symbol 弹跳/脉冲/替换、数字滚动过渡

## 📦 安装与构建

### 下载

当前目标版本：[MenuTools v1.1.6](https://github.com/Monkey0803/MenuTools/releases/tag/v1.1.6)

两种安装包任选其一：

- `MenuTools-1.1.6.dmg`：打开后把 `MenuTools.app` 拖入「应用程序」
- `MenuTools-1.1.6.zip`：解压后将 `MenuTools.app` 拖入「应用程序」

源码由 GitHub 按 tag 自动提供（Source code zip / tar.gz）。每个 Release 说明里会附上下载文件的 SHA-256，便于校验。

> GitHub Release 的实际签名类型以对应版本说明为准。没有 Developer ID 与 notarization 凭据时，发布包使用项目自签名证书或 ad-hoc 签名，不会宣称已经 notarize。

### 首次打开

如果 macOS 阻止打开 App：

1. 双击打开 App，等待 macOS 阻止。
2. 打开「系统设置 → 隐私与安全性」。
3. 找到底部的安全提示。
4. 点击「仍要打开 / Open Anyway」。
5. 在随后出现的确认窗口中再次点击「打开」。

也可以在 Finder 中右键点击 `MenuTools.app`，选择「打开」。

如果仍无法打开，并且你确认 App 来自本项目的 GitHub Release，可在包含 App 的目录中执行：

```bash
sudo xattr -dr com.apple.quarantine MenuTools.app
```

> `xattr` 会移除下载隔离标记，只应对可信且已校验来源的 App 使用。优先使用「仍要打开」，不要关闭系统 Gatekeeper。

### 环境要求
- macOS 26.0+（Liquid Glass API 要求）
- Xcode 26+ / Swift 6 工具链

### 构建
```bash
git clone https://github.com/Monkey0803/MenuTools.git
cd MenuTools
./build.sh          # 编译、打包、签名，安装到 /Applications 并启动
```

产物位于 `dist/MenuTools.app`。默认流程还会替换 `/Applications/MenuTools.app`、重启 Finder 并启动应用；如只需构建，可用 `./build.sh --no-install`（仍会启动 `dist/MenuTools.app`，必要时重启 Finder）。

> 当前使用 ad-hoc 签名，仅限本机运行；分发需替换为开发者证书。

## 🔐 权限说明

首次使用对应功能时系统会弹出授权请求：

| 权限 | 用途 | 触发功能 |
|---|---|---|
| 自动化 → Finder | 读取最前窗口路径 | 终端打开 |
| 自动化 → Finder | 清空废纸篓 | 快捷操作中心 |
| 自动化 → 系统事件 | 外观/程序坞/菜单栏设置 | 深浅色、程序坞、菜单栏 |
| 蓝牙 | 读取 BLE 设备电量 | 蓝牙设备电量 |
| 通知 | 送达高流量与月度额度提醒 | 网络监控 |
| 屏幕录制 | 允许截取屏幕内容 | 截屏到剪贴板 |
| 屏幕录制 | 允许截取当前窗口、自定义区域和长截图 | 截图与标注 |
| 系统音频录制 | 捕获正在发声 App 的音频并以独立增益重放 | 音频 |
| 辅助功能 | 读取和设置前台窗口位置、尺寸 | 窗口管理 |
| 辅助功能 | 接收全局键盘事件并触发场景 | 场景快捷键、专注模式 |
| 辅助功能 | 合成 ⌘V 把内容贴回上一个 App | 剪贴板自动粘贴 |
| 辅助功能 | 读取菜单栏图标，并在断言隐藏期间转发系统图标的点击 | 菜单栏图标整理 |
| 完整磁盘访问 | 操作系统开关「在菜单栏中显示」，在不影响时钟/电量/Wi‑Fi 点击的前提下隐藏图标 | 菜单栏图标整理 |

若误点拒绝，可在 **系统设置 → 隐私与安全性** 中重新开启。通知被拒绝后在 **系统设置 → 通知 → MenuTools** 重新允许；网络监控设置页会显示当前通知授权状态，并在被拒时提供直达系统设置的入口。静音、防止锁屏、夜览、剪贴板历史记录和清理类功能无需任何权限（剪贴板自动粘贴除外）。

## 🛠 技术实现

| 模块 | 方案 |
|---|---|
| 菜单栏常驻 | SwiftUI `MenuBarExtra`（window 风格）+ `LSUIElement` |
| 液态玻璃 | macOS 26 原生 `glassEffect` / `GlassEffectContainer` / `glassEffectID` |
| Finder 路径 | AppleScript（NSAppleScript） |
| 深浅色 / 程序坞 / 菜单栏 | 系统事件 AppleScript |
| 防止锁屏 | IOKit `IOPMAssertionCreateWithName` |
| 夜览 | CoreBrightness 私有框架 `CBBlueLightClient`（运行时动态调用，带能力检查） |
| 蓝牙电量 | 四通道合并：IORegistry + IOBluetooth 私有 getter + system_profiler（补齐 AirPods 分量）+ CoreBluetooth GATT 180F/2A19（BLE 键鼠） |
| DerivedData | FileManager 递归容量统计（后台线程）+ 清理 |
| 快捷操作中心 | Process、Finder AppleScript、系统设置 URL 和 `screencapture` |
| 截图与标注 | ScreenCaptureKit 原生像素采集、冻结选区、窗口捕获、跨显示器合成、Vision 位移估计、PNG 拼接和 OCR/二维码识别；截图可复制到剪贴板或进入内置标注器 |
| 剪贴板历史 | 1 秒轮询 `NSPasteboard`、SQLite 元数据与二进制分离存储（结构版本校验 + 迁移）、口令加密归档、共享文件夹自动同步（钥匙串口令 + 间隔调度）、Vision OCR/二维码识别（进程级串行闸门 + 失败重试与手动重试）和 CGEvent 合成粘贴 |
| 音频 | 公开 Core Audio Process Tap、私有 Aggregate Device 和 IOProc；只为低于 100% 的 App 建立路由，退出或失败时销毁 Tap 并恢复原音 |
| 网络状态 | CoreWLAN、网络接口地址、VPN 状态和按需 URLSession 探针 |
| 网络监控 | `/usr/bin/nettop` 进程采样、SQLite/WAL 历史、诊断、额度提醒和可选脱敏导出 |
| 电池健康 | `system_profiler SPPowerDataType -json`，无内置电池时静默降级 |
| 显示器工具 | `NSScreen` + CoreGraphics 显示模式枚举和切换 |
| 存储分析 | 后台分批递归统计指定目录并发布中间结果，支持取消与结果缓存；清理前校验路径、保留目录本身且不操作 Downloads |
| App 启动器 | NSWorkspace 应用发现、搜索、收藏和启动 | App 快速启动器 |
| 配置场景 | 组合应用启动、外观、专注、音频、桌面图标和防止锁屏动作 | 配置场景 |
| 窗口管理 | Accessibility API 调整窗口位置、尺寸和显示器；NSEvent 全局拖拽监听驱动边缘吸附与落点预览；连按循环、按应用尺寸记忆、布局预设和应用规则持久化；设置页按任务拆成布局/吸附/预设/规则四个子页，布局按形状族分组（默认只展开基础布局）并提供搜索，快速面板同样可搜索 | 窗口管理 |
| 专注模式 | Control Center 辅助功能脚本，失败时回退到系统设置 | 专注模式 |
| 菜单栏图标整理 | Accessibility 枚举各进程的 `AXExtrasMenuBar`；系统开关走带容器的 CFPreferences 私有调用，兜底用 MenuBarClientCore 的 assessment mode 断言并转发系统图标点击 | 菜单栏图标整理 |
| 全局快捷键 | NSEvent 全局/本地键盘监听、快捷键持久化和冲突检测 | 场景快捷键 |
| 检查更新 | Sparkle 标准更新器 + Ed25519 签名 appcast |

项目结构：

```
MenuTools/
├── Package.swift               # SPM 工程
├── build.sh                    # 一键打包脚本
├── release.sh                  # 发布预检与打包（github 自签名 / developer-id 公证）
├── appcast.xml                 # Sparkle 更新源模板
├── Resources/                  # Info.plist / 图标
├── Scripts/                    # 图标生成与 API 验证脚本
└── Sources/MenuTools/
    ├── MenuToolsApp.swift      # 入口 + 菜单栏图标配置
    ├── MenuPanelView.swift     # 液态玻璃主面板
    └── Services/               # 各功能服务（单一职责）
```

### 网络监控验证

网络监控依赖系统 `nettop` 的实际输出；提交或系统大版本升级后，可先跑短时 smoke test：

```bash
swift Scripts/test_network_traffic.swift --duration 30 --connections --strict
```

长时间稳定性回归可持续 8 小时采样（不主动产生下载流量）：

```bash
swift Scripts/test_network_traffic.swift --duration 28800 --interval 10 --no-download --strict
```

脚本会输出每次采样耗时、进程行数、非零流量行和汇总结果；之后在 MenuTools 设置页核对 App、速率和连接明细。需要逐项人工验收时用 [网络监控运行时验收清单](docs/network-traffic-acceptance.md)（覆盖实时速率、连接明细、筛选、历史悬停、菜单栏网速、通知权限、额度提醒、导出脱敏、数据清除与插件归属）。

> 已归档的参考基线：2026-09-11 的 8 小时回归为 2857/2857 次采样成功、0 失败、平均 72ms、最大 133ms。

### 剪贴板验证

剪贴板的图片识别与自动粘贴依赖系统能力（Vision、辅助功能、CGEvent），可用独立脚本回归：

```bash
swift Scripts/test_clipboard_autopaste.swift                # 粘贴板读写、图片/富文本表示、Vision 二维码识别
swift Scripts/test_clipboard_autopaste.swift --interactive   # 追加合成 ⌘V 的端到端粘贴验证（会覆盖系统剪贴板）
```

`--interactive` 需要先授予辅助功能权限，并在提示后 5 秒内点击任意可编辑输入框；默认非交互模式只使用私有粘贴板，不会改动系统剪贴板。

### 窗口管理验证

窗口布局与拖动吸附依赖辅助功能 API，可用独立脚本回归：

```bash
swift Scripts/test_window_management.swift                # 只读检查：权限、多显示器几何、坐标往返、AX 属性可读性
swift Scripts/test_window_management.swift --interactive   # 追加写入验证：移动前台窗口到左半屏并还原
```

拖动吸附与落点预览只在真实拖拽时才会走到，排查时打开诊断日志：

```bash
touch /tmp/menutools-snap-debug     # 下次启动后写 /tmp/menutools-snap.log：命中测试结果、标题栏判定、预览落点、松手吸附
rm /tmp/menutools-snap-debug        # 关闭（默认不写任何日志）
```

注意：CGEvent 合成的鼠标事件在 macOS 26 上不会投递给 `NSEvent` 全局监听，拖拽行为无法脚本化验证，只能手动拖一次。逐项验收步骤见 [`docs/window-management-acceptance.md`](docs/window-management-acceptance.md)。

### 菜单栏图标整理验证

私有接口与 AX 枚举可用独立脚本回归（脚本以终端的 TCC 身份运行，需先给终端授予对应权限）：

```bash
swift Scripts/test_menu_bar_private_api.swift                 # 私有框架、类与 CFPreferences 符号
swift Scripts/test_menu_bar_private_api.swift --dump-items    # 各进程的菜单栏图标（需辅助功能）
swift Scripts/test_menu_bar_private_api.swift --native-states # 系统开关（需完整磁盘访问）
```

逐项人工验收（隐藏/显示、悬停、快捷键、自动重隐、原生与断言两条路径、停用插件后的恢复）见 [菜单栏图标整理验收清单](docs/menu-bar-organizer-acceptance.md)。

### 系统监控与音频验证

系统监控的采样与音频的单 App 音量控制依赖系统能力，可用独立脚本回归：

```bash
swift Scripts/test_powersources.swift     # 电源与内存相关信息源可读性
swift Scripts/test_memory_metrics.swift   # 内存口径对照：已用（活跃+常驻+压缩）vs 旧口径 total-free，附分区求和校验
swift Scripts/test_app_volume_tap.swift   # 单 App 音量依赖的音频 Process Tap（会打印真实输入/输出缓冲布局）
swift Scripts/test_audio_device_channels.swift  # 每个设备当前的输入/输出声道数（定位「输出 1 声道」这类接管失败）
swift Scripts/test_screen_lock.swift      # 锁屏通道路径探测（默认不锁屏；加 --lock 才会真的锁）
```

设置页的滚动长度也可回归：`swift Scripts/test_settings_layout.swift` 会逐个切换窗口管理/系统监控/音频三个页面共 13 个子页，测量内容高度并与基线对照。逐项验收步骤见 [`docs/system-and-audio-acceptance.md`](docs/system-and-audio-acceptance.md)。

### 用链接触发功能

菜单栏应用本身没有窗口，但可以用 `menutools://` 链接触发功能，便于 Raycast、快捷指令和脚本调用：

```bash
open "menutools://window?layout=left-half"        # 套用指定布局
open "menutools://action?name=maximize"           # 与 Rectangle 的 execute-action 命名习惯一致
open "menutools://preset?name=开发"                # 套用固定尺寸预设
open "menutools://scene?name=demo"                # 应用场景（work / demo / night）
open "menutools://quick-action?name=lock-screen"  # 执行快捷操作
open "menutools://settings?tab=runtime-status"    # 打开设置页
```

布局名与快捷操作名用 kebab-case，由各自的枚举名推导（`left-half`、`top-left-sixth`、`stash-left`、`lock-screen`、`flush-dns`…），全部 60 种布局、场景与快捷操作都可用；`quick-action` 的参数也接受驼峰写法（`lockScreen`）。

## 🔄 发布更新

更新功能使用 **[Sparkle](https://github.com/sparkle-project/Sparkle)**，由 Sparkle 负责 appcast 检查、下载、Ed25519 签名校验、安装和重启：

1. 把这一版的更新内容写进 `Resources/ReleaseNotes.md`（新增一段，标题形如 `## 1.1.2 — 2026-09-20`），并在 `Resources/{zh-Hant,en,ja,ko}.lproj/ReleaseNotes.md` 补齐同版本翻译。应用内按所选语言显示；`release.sh` 会校验五语种段落并嵌入 appcast。
2. 修改 `Resources/Info.plist` 中的 `CFBundleShortVersionString` 和 `CFBundleVersion`，然后提交，确保工作区干净（脚本会校验）。
3. 选择发布模式：

   **GitHub 开源分发（默认，自签名）**
   ```bash
   ./release.sh          # 等价于 RELEASE_MODE=github
   ```
   脚本会跑测试、Release 构建、用 `MenuTools Self-Signed` 签名、打包 ZIP 与 DMG、生成带 Ed25519 签名的 `dist/appcast.xml`，并打印三个资产的 SHA-256。私钥默认取 `.cert/sparkle_ed25519_private_key`（该目录已被 gitignore）。

   **Developer ID 正式分发（需要 Apple 开发者凭据）**
   ```bash
   export CODESIGN_IDENTITY="Developer ID Application: ..."
   export NOTARY_PROFILE="menutools-notary"
   export SPARKLE_PUBLIC_ED_KEY="..."
   export SPARKLE_PRIVATE_ED_KEY_FILE="/secure/path/sparkle_ed25519_private_key"
   RELEASE_MODE=developer-id ./release.sh
   ```
   这条路径额外做 notarization、stapling 与 `spctl` 校验；没有 Developer ID 时无法使用。
4. 脚本会自动生成 `docs/release-notes-<版本>.md`：更新内容从 `Resources/ReleaseNotes.md` 派生，三个资产的 SHA-256 自动填入。需要补充额外验证条目时写进 `docs/release-verification-<版本>.md`，它会并入「验证」章节。只改文案想重新生成时：
   ```bash
   RELEASE_NOTES_ONLY=1 ./release.sh                    # 沿用上次记录的测试数量
   RELEASE_NOTES_ONLY=1 RELEASE_TEST_COUNT=582 ./release.sh   # 显式指定测试数量
   ```
5. 用生成好的说明创建 Release：
   ```bash
   gh release create v1.1.6 \
     dist/MenuTools-1.1.6.zip dist/MenuTools-1.1.6.dmg dist/appcast.xml \
     --title "MenuTools 1.1.6" \
     --notes-file docs/release-notes-1.1.6.md \
     --target main
   ```
   创建前先让 `main` 包含本次发版提交：`--target main` 会把 tag 指向 `main` 的头，所以要先 `git push origin <版本分支>`，再 `git checkout main && git merge --ff-only <版本分支> && git push origin main`，最后切回版本分支。否则 tag 会落到上一个版本上。

   `appcast.xml` 必须以这个文件名上传（`SUFeedURL` 指向 `releases/latest/download/appcast.xml`），否则客户端收不到自动更新；源码压缩包由 GitHub 按 tag 自动提供。

Sparkle 更新默认使用 `Resources/Info.plist` 中的 `SUFeedURL`。如果更新源不在 GitHub，可在发布时覆盖下载地址前缀：

```bash
export SPARKLE_DOWNLOAD_URL_PREFIX="https://your-server/releases/"
```

## ⚠️ 已知限制

- 夜览与经典蓝牙耳机电量依赖系统私有 API，系统大版本升级后可能失效（代码已做能力检查，失效时静默降级不会崩溃；`Scripts/` 内有验证脚本可快速回归）
- 「锁定屏幕」依赖 `login.framework` 的私有符号 `SACLockScreenImmediate`：macOS 26 起系统已移除旧版 `CGSession` 路径，因此改用该符号（不需要任何权限）；符号缺失时会明确提示「此系统没有可用的锁屏通道」，用 `swift Scripts/test_screen_lock.swift` 可回归
- 内存「已用」按活跃 + 常驻 + 压缩统计，**不含**文件缓存（这是 macOS 的通行口径）；因此数值会明显低于 `total - free` 那种算法，与活动监视器的「已用内存」同量级
- 不上报电量的蓝牙设备（部分白牌耳机）无法显示电量
- AirPods 充电盒电量仅在开盖/刚连接时由系统上报
- 单 App 音量需要系统音频录制权限；DRM 或无法被公开 Process Tap 捕获的音源会保持系统原始音量
- 受保护音源（如受 DRM 保护的音乐/视频）建立 tap 后可能只得到静音：面板会在「正在处理却持续无声」超过 5 秒时给出提示（仅提示，不改动音频行为）；**注意这条判据未经真机验证**——需要真实的受保护音源投放才能确认表现
- 进程 tap 固定是立体声，会按输出设备**当前**的声道数映射（蓝牙耳机通话模式下只有 1 个声道时自动下混，5.1 等更宽输出只占前几个声道）；左右平衡只作用于前两个声道，单声道输出不参与平衡；两者都需要为该 App 建立路由（会出现在「系统音频录制」的使用中）
- 清空废纸篓和截屏功能受 macOS 的自动化、屏幕录制权限控制；拒绝权限时会在面板显示失败原因
- 快捷键冲突检测可识别系统快捷键和其他应用通过 Carbon 注册的独占热键；使用私有事件监听器的应用无法通过公开 API 完整枚举
- 剪贴板历史依靠轮询系统剪贴板工作，只保存复制后的内容；macOS 不提供复制来源，因此「排除 App」按复制时的前台 App 判断
- 图片文字识别依赖本地 Vision，系统负载很高时可能短暂返回空结果；失败会自动重试，并在下次打开剪贴板面板时补试
- 剪贴板共享同步的集合是「置顶内容 + 常用片段」：删除置顶条目、片段或分组都会作为删除动作同步到其他设备（墓碑保留 30 天），删除分组时组内片段回到默认分组
- 置顶状态、标题/标签/备注、片段重命名与收藏都按「最后修改时间较新的一方」合并，因此取消置顶也会传播；图片自动识别属于派生结果，不参与冲突比较，不会压掉你在其他设备上的编辑
- 共享文件被别的设备同时改写时，同步会带新内容重新合并（最多 3 次）；持续争用会额外写出 `MenuTools-Clipboard.conflict-<时间戳>.mtclipsync`，并在设置页提示你在 Finder 中处理
- 窗口管理依赖「辅助功能」权限；未授权时布局快捷键和边缘吸附不会生效，设置页会给出提示
- 拖动吸附在「光标进入吸附带」或「窗口边缘已贴住屏幕边缘」时触发：抓标题栏中部拖动时窗口先到边、光标往往还离屏幕边缘很远，两种判据都会生效
- 精细吸附区域（Rectangle 风格）默认关闭：开启后顶边→最大化、底边按三分区、上下半屏改由左右边缘的上/下三分之一区域提供，改变的是吸附区域的映射而不是布局本身
- 应用规则的标题过滤只在自动应用时参与判断；弹窗、系统对话框和表单会被自动跳过
- 吸附区域动作可以逐个改成任意布局（设置页「吸附区域动作」），恢复默认会把所有区域的内置动作还原；精细模型独有的分区（底边三分区、边缘上/下三分之一）沿用内置动作，不参与自定义
- 应用规则的「只作用于首个（主）窗口」在取不到主窗口信息时按“是主窗口”处理，宁可多套用一次也不让规则静默失效
- 全屏窗口不参与多窗口网格排列，也不会出现在拖动吸附的目标里
- 部分应用会限制窗口最小尺寸，设置过小的布局（例如六分之一）时窗口可能保持较大尺寸
- 固定尺寸预设只记录窗口的位置与尺寸，不绑定具体显示器；更换显示器后套用时会被夹取回当前显示器的可用区域
- 连按半屏跨显示器需要至少两台显示器且默认关闭，可在设置里开启
- 左右显示器移动按显示器实际水平位置选择；跨桌面移动依赖 macOS 私有 SkyLight 接口，系统拒绝时会显示错误
- 网络监控依赖系统 `/usr/bin/nettop` 的进程级采样：只能按进程/App 汇总，无法把同一进程的流量拆到各个远端目标（连接明细只展示当前连接与端点）；网卡筛选走的是 nettop 的接口类别（external、wifi、wired、awdl、expensive、loopback），不是物理网卡名，VPN（utun）等隧道不会单列
- 网络监控的历史趋势、排名和今日/本月统计来自本机累积采样：刚开启时没有历史数据，需要运行一段时间才会出现；系统大版本升级后若 nettop 输出字段变化，可跑 `Scripts/test_network_traffic.swift` 回归
- 高流量与月度额度提醒需要通知权限；被拒绝时提醒不会送达，网络监控设置页会显示状态并提供跳转系统设置的按钮

- 菜单栏图标整理只支持 macOS 27：系统的按应用隐藏模型从 27 才开始；macOS 26 上功能页只显示说明，不做任何改动
- 私有隐藏断言（MenuBarClientCore 的 assessment mode）只在 Developer ID 签名的构建上被系统采纳：自签名构建会显示「断言无效」，此时应使用需要完整磁盘访问的原生开关，或按 `release.sh` 的 developer-id 模式发布
- 系统开关保存在 `group.com.apple.controlcenter` 的受保护偏好里，格式随系统版本可能变化：读取失败会退回断言并在诊断里给出原因，不会崩溃
- 菜单栏图标由 MenuBarAgent 统一绘制，macOS 27 不允许逐个拖拽排序，本功能只决定「哪些 App 可见」；多显示器与独立空间以系统行为为准
- 断言生效期间系统会吞掉时钟/电量/Wi‑Fi 的点击，功能用 CGEvent 转发补偿（约 120ms 空窗）；出现异常时可在设置页关闭「转发系统图标点击」并改用原生开关
- 快捷键固定为 `⌃⌥⌘B`，不参与全局快捷键冲突检测；被其他 App 占用时设置页会提示注册失败

## 🙏 鸣谢

- 滚动增强功能的技术思路参考了 [Mos](https://github.com/Caldis/Mos)（复制事件模板改写 pointDelta 直投目标进程、CVDisplayLink 逐帧插值、峰值滤波去起始抖动、buffer/current 缓动模型、加速/转换/禁用修饰键等）。本项目未复制 Mos 源码；Mos 采用 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) 许可，在此署名致谢。
- 菜单栏图标整理移植自 [Bar27](https://github.com/ATTILA-KRB/bar27)（GPLv3）；其隐藏断言、AX 读取、点击转发与系统开关规则又改编自 [Ice](https://github.com/jordanbaird/Ice) PR #995、[Barometer](https://github.com/mackid1993/Barometer) 与 [Thaw](https://github.com/thaw-app/Thaw)（均 GPLv3）。来源与许可说明见 [NOTICE.md](NOTICE.md)。
- 文本操作模块移植了 [OpenClip](https://github.com/ganeshmshetty/openclip) 的相关源码；来源、版本和版权声明见 [NOTICE.md](NOTICE.md)。

## 📄 License

[AGPL-3.0](LICENSE)。原有 MenuTools 代码的 MIT 版权声明保留在 [LICENSE-MIT.original](LICENSE-MIT.original)，源码移植记录见 [NOTICE.md](NOTICE.md)。
