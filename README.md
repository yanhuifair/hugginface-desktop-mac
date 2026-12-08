# HF Hub — Hugging Face CLI 的 macOS 图形客户端

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![CI](https://github.com/yanhuifair/hugginface-desktop-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/yanhuifair/hugginface-desktop-mac/actions/workflows/ci.yml)

一个原生 SwiftUI 编写的 macOS 27 应用,把官方 `hf` CLI([huggingface/huggingface_hub](https://github.com/huggingface/huggingface_hub))包装成图形界面:搜索和下载模型/数据集/空间、管理缓存、创建仓库、查看作业,以及内置终端。

所有操作都通过调用本机 `hf` 可执行文件完成,应用本身不接触你的 token。

## 功能

- **概览** — CLI 版本与路径、登录状态、本地缓存统计、最近任务
- **账户** — 浏览器登录 / Token 登录、令牌列表、退出登录
- **模型 / 数据集 / 空间** — 搜索、排序、详情(文件列表、运行状态、参数量),一键下载到本地文件夹(实时日志、可取消、支持 include/exclude/revision)
- **我的仓库** — 列出你的仓库、新建仓库、删除仓库(需登录)
- **缓存** — 缓存仓库与大小统计、清理失效版本、移除单个条目、校验
- **作业** — 作业列表与状态、查看日志、取消作业(需登录)
- **命令中心** — 覆盖 hf CLI 全部命令组的通用运行器:左侧选命令组、中间选子命令(运行时从 `hf … --help` 解析),右侧显示帮助、参数输入(支持引号包裹)、JSON/文本输出;buckets、endpoints、discussions、papers、collections、webhooks、sandbox 等没有专门界面的命令都在这里跑
- **终端** — 直接运行任意 `hf` 子命令,带快捷命令,参数支持引号切分
- **任务中心** — 所有长时间操作(下载、上传、清理等)都在后台任务中执行,实时输出、可取消

## 环境要求

- macOS 27+(Xcode 27 / Swift 6.4 编译)
- 已安装 `hf` CLI:

```bash
curl -LsSf https://hf.co/cli/install.sh | bash
```

应用会自动检测 `~/.local/bin/hf`、`/opt/homebrew/bin/hf`、`/usr/local/bin/hf` 及 PATH;检测不到时可在「设置」中手动指定路径。

## 构建与运行

```bash
# 构建 .app(内部执行 swift build -c release + 打包 + ad-hoc 签名)
Scripts/package_app.sh

# 运行
open "HF Hub.app"

# 无界面自检(验证二进制检测、CLI 调用、JSON 解析链路)
.build/release/HFHub --selftest
```

也可以直接用 Xcode 打开 `Package.swift` 构建运行。

## 项目结构

```
Sources/HFHub/
├── App.swift                 # 入口(--selftest 分支 + SwiftUI App)
├── SelfTest.swift            # 命令行自检
├── Core/
│   ├── HFCLI.swift           # 二进制检测、Process 执行器(流式输出/取消/ANSI 清理)、JSON 提取
│   ├── TaskCenter.swift      # 后台任务中心(实时日志、取消、状态)
│   ├── AppState.swift        # 全局状态(CLI 路径、版本、登录状态)
│   └── Formatting.swift      # 数字/字节/日期/大小格式化
├── Models/
│   └── HubModels.swift       # HubRepo、CacheEntry、JSONValue 等解码模型
└── Views/                    # 各页面(概览/账户/模型/数据集/空间/仓库/缓存/作业/终端/任务/设置)
```

## 多语言

界面支持中文与英文:所有文案以中文原文为 key,经 `L()` 查找(`Sources/HFHub/Core/Localization.swift`),英文翻译表在 `Core/LocalizationEN.swift`。设置页「语言」可选跟随系统 / 中文 / English,切换后 app 自动重启生效;默认跟随系统(不存显式值),按系统首选语言归到受支持的两种。带变量的文案用 `%d` / `%@` 占位符(与 SwiftUI 插值占位符不同,是自定义模板)。

## App 图标

使用 Hugging Face 官方 logo(取自 huggingface.co 站点静态资源 `huggingface_logo-noborder.svg`,存于 `Assets/`)。`Scripts/package_app.sh` 在缺少 `Assets/AppIcon.icns` 时会用 `qlmanage` + `iconutil` 从 `Assets/huggingface-logo-square.svg` 自动重新生成。

图标适配明暗主题:打包时会从 `Assets/huggingface-logo-square-light.svg` / `-dark.svg` 渲染出 `AppIconLight.png`(白底)与 `AppIconDark.png`(深底 #1C1C1E)两个变体放入 bundle,app 启动及系统外观切换时按 `NSApp.effectiveAppearance` 自动切换 Dock 图标(`DockIconTheme`,见 `Sources/HFHub/App.swift`)。Finder/Launchpad 使用的 `Assets/AppIcon.icns` 为白底圆角版(系统不支持按主题切换 bundle 图标)。渲染统一经 `Scripts/mask_corner.swift` 做圆角裁剪(qlmanage 会把透明背景压成白色)。

## 实现说明

- 列表与详情数据来自 `hf ... --json`;对 jobs / repos list 这类结构不固定的接口,用通用 `JSONValue` 解码并原样展示。
- `hf` 在某些终端环境下会在 JSON 后向 stdout 追加警告行,`HFJSON.extractPayload` 用括号匹配提取完整 JSON 值。
- 下载等长任务的输出按行流式收集,清理 ANSI 控制符后展示,日志上限 400KB。

## 版本与发布

版本号以仓库根目录的 `VERSION` 文件为单一来源(如 `1.0.0`):

- `Scripts/package_app.sh` 打包时把它写入 app 的 `Info.plist`(`CFBundleShortVersionString`),设置页底部与系统「关于 HF Hub」面板随之显示。
- `Scripts/release.sh` 负责打包发布,产物在 `dist/`(zip + SHA256SUMS):

```bash
# 仅本地打包
Scripts/release.sh

# 创建 Draft Release(tag 必须与 VERSION 一致,如 v1.0.0)
Scripts/release.sh v1.0.0

# 创建正式 Release(需要 gh 已登录)
Scripts/release.sh v1.0.0 --publish
```

推送 `v*` tag 会触发 `.github/workflows/release.yml`,自动完成构建、打包并发布 Release(使用 `GITHUB_TOKEN`)。

CI(`.github/workflows/ci.yml`)在每次推送 / PR 时构建并自检。构建需要 Xcode 27(Swift 6.4 / macOS 27 SDK);GitHub 托管 runner 镜像尚未更新到该版本时,构建步骤会自动跳过并在日志中给出警告,镜像可用后无需改动即恢复。

Bundle 为 ad-hoc 签名(未公证),下载后首次打开如被 Gatekeeper 拦截,请执行:

```bash
xattr -dr com.apple.quarantine "HF Hub.app"
```

## 打赏

如果这个项目对你有帮助,欢迎请作者喝杯咖啡:

![微信打赏码](tip.JPG)

## 协议

[MIT](LICENSE) © 2026 Hui Yan。
