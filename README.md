# LumiSnap · 免费开源的 Mac 分屏与窗口管理工具

**用快捷键把两个窗口排成 1∶2，把整套桌面存成工作区。临时放大窗口后，点一下就能恢复布局。**

[English README](README_EN.md) · [下载正式版](https://github.com/pikecode/LumiSnap/releases/latest) · [更新日志](CHANGELOG.md) · [参与贡献](CONTRIBUTING.md) · [安全反馈](SECURITY.md)

LumiSnap 是 PikeCode 用 Swift 和 AppKit 开发的 macOS 菜单栏应用。它支持拖拽贴边、快捷键分屏、自定义网格和多显示器工作区。适用于 macOS 14 及以上的 Apple Silicon 和 Intel Mac。窗口排版在本机完成，无需账号，也没有第三方运行依赖。

## 一分钟搭好写作工作区

1. 打开 Safari，按 `⌃⌥D` 将参考资料放在左侧 1/3。切到备忘录，按 `⌃⌥T` 将编辑区放在右侧 2/3。
2. 打开菜单栏的「工作区布局」，选「从当前桌面创建工作区」，命名为「查资料写稿」。在偏好设置中移除不需要的窗口规则，也可以为工作区绑定快捷键。
3. 下次写稿时，从菜单栏选择这个工作区。LumiSnap 会按规则放置可用窗口，也能按设置启动尚未运行的应用。

![工作区示例，Safari 在左侧三分之一，备忘录在右侧三分之二](docs/images/workspace-zh.png)

工作区保存应用、显示器和窗口位置。具体网页、文档及编辑进度由各应用管理。若应用限定了窗口宽度，实际比例可能会有差异。

> 仓库中的 v1.0.1 处于测试阶段。截图与下文的接缝等待、系统平铺检查对应此版本。已发布的安装包请以 GitHub Releases 为准。

---

## 核心特性

- **拖拽贴边吸附 + 原生毛玻璃落点预览**：拖动任意窗口靠近屏幕四边、四角或底边三等分热区时，实时显示无焦点暗色毛玻璃落点预览（支持系统「减弱动态效果」），松手即精确吸附，按 `ESC` 或拖离边缘即取消，内置迟滞防抖避免临界抖动。
- **全套可自定义全局快捷键**：基于 Carbon `RegisterEventHotKey` 低延迟响应，覆盖二分、四分、三分、两三分、最大化、近似最大化、居中、还原（Undo Snap）及跨显示器移动，支持连按快捷键循环比例（`1/2 → 2/3 → 1/3`）与主动冲突检测提示。
- **自定义分屏布局模板 & 拖拽网格热区**：内置 `30/70`、`65/35`、超宽屏三栏 `1:2:1`（`25/50/25`）、主辅 `60/40` 四套高频预设，支持在设置页可视化新建与编辑任意百分比区域、为单区域绑定独立快捷键；拖动窗口时按住 `⌥ Option`（可自定义）即可弹出毛玻璃网格热区直接拖入。
- **修饰键任意位置移动 & 九宫格缩放**：无需瞄准标题栏或 1px 窗口边缘——按住 `⌃⌥` 即可在窗口任意区域平滑拖动窗口（支持后台窗口，并无缝联动贴边吸附预览）；按住 `⌃⌥⇧` 按光标所在九宫格自然拉伸对应边缘或角落（内置 8pt 死区防误触快捷键）。
- **一键工作区布局**：一键采集当前桌面所有可见标准窗口的应用、目标屏幕与相对比例生成可编辑工作区；支持从菜单栏或全局快捷键一键恢复（可勾选自动启动未运行应用），拔掉外接副屏时自动平滑回落主屏。
- **窗口外边距 / 间隙调节 & 应用黑名单**：支持 `0–24 pt` 外边距（Outer Padding）与相邻窗口间隙（Inner Gap）实时可视化调节，支持最大化忽略外边距；一键忽略前台应用或从 `/Applications` 添加排除列表。
- **多显示器与 Electron 深度适配**：原生兼容左侧负坐标副屏（如双 4K 布局 `-2048..0` + `0..2048`）、竖向叠放多屏及不同分辨率跨屏缩放；内置 Chrome / VS Code / Slack / Electron 的 `AXEnhancedUserInterface` 兼容修复与最小窗口尺寸防溢出校准。

---

## 安装与首次使用

### 方式一：下载 DMG 安装包（推荐）

从 [GitHub Releases](https://github.com/pikecode/LumiSnap/releases) 下载同一版本的 `.dmg` 和 `.dmg.sha256` 文件。安装包支持 macOS 14 及以上的 Apple Silicon 和 Intel Mac。在下载目录打开终端，按版本号替换下面的文件名。

```bash
shasum -a 256 -c LumiSnap-1.0.1-universal.dmg.sha256
```

1. 看到 `OK` 后打开 DMG，将 `LumiSnap.app` 拖入「应用程序」，从那里启动。
2. 发行说明会标明签名方式。临时签名版未经 Apple 公证，首次打开时 macOS 可能会拦截。仅在确认来源可信且校验通过后，按 [Apple 安全指引](https://support.apple.com/zh-cn/102445)在「系统设置 → 隐私与安全性」中选择「仍要打开」。如果校验失败、提示已损坏或检测到恶意软件，请停止安装。
3. 在「系统设置 → 隐私与安全性 → 辅助功能」中允许 LumiSnap 控制窗口。更新临时签名版后可能需要重新授权。点击菜单栏的分屏图标即可打开设置。

### 方式二：Homebrew

[官方 Tap](https://github.com/pikecode/homebrew-tap) 提供已发布的稳定版。已手动安装的用户请先核对版本，避免覆盖更新的本地构建。首次打开时的安全检查和辅助功能授权与 DMG 安装相同。

```bash
brew tap pikecode/tap
brew install --cask pikecode/tap/lumisnap
```

### 方式三：从源码构建安装

需要 macOS 14+ 与 Xcode 15.3+（Swift 5.10+）：

```bash
git clone https://github.com/pikecode/LumiSnap.git
cd LumiSnap
swift test
./scripts/bundle.sh --install          # 构建当前架构并安装到 /Applications/LumiSnap.app
./scripts/bundle.sh --universal --dmg  # 构建 Universal Binary 与 .dmg + .sha256
```

### 拖拽吸附与系统平铺

多屏之间的公共边缘需要停留约 150 毫秒才会显示预览并吸附。屏幕外边缘仍即时响应。

在 macOS 15 或更高版本上，如果拖拽时出现两套预览或窗口跳动，可从菜单栏检查系统平铺手势。LumiSnap 只读取相关开关，无法确认的选项会提示手动核对。可在「系统设置 → 桌面与程序坞 → 窗口」关闭重叠手势，也可暂停 LumiSnap 拖拽吸附和拖拽网格，保留快捷键。

---

## 默认快捷键一览

所有快捷键均可在「偏好设置 → 快捷键」中点击按键胶囊自定义、清除或一键恢复默认：

| 分组 | 动作 | 默认快捷键 |
| :--- | :--- | :--- |
| **二分屏** | 左半屏 / 右半屏 / 上半屏 / 下半屏 | `⌃⌥←` / `⌃⌥→` / `⌃⌥↑` / `⌃⌥↓` |
| **四分屏** | 左上 / 右上 / 左下 / 右下 `1/4` | `⌃⌥U` / `⌃⌥I` / `⌃⌥J` / `⌃⌥K` |
| **三分屏** | 左 `1/3` / 中 `1/3` / 右 `1/3` | `⌃⌥D` / `⌃⌥F` / `⌃⌥G` |
| **两三分** | 左 `2/3` / 右 `2/3` | `⌃⌥E` / `⌃⌥T` |
| **常用动作** | 最大化 / 近似最大化 / 居中 / 还原 | `⌃⌥↩` / `⌃⌥⇧↩` / `⌃⌥C` / `⌃⌥⌫` |
| **多显示器** | 移至下一显示器 / 上一显示器 | `⌃⌥⌘→` / `⌃⌥⌘←` |
| **拖拽增强** | 拖拽显示自定义布局网格 | 拖动窗口时按住 `⌥ Option` |
| **修饰键移缩** | 任意位置移动 / 九宫格缩放 | 按住 `⌃⌥` / `⌃⌥⇧` 移动光标 |

---

## 项目架构

```text
Sources/
├── LumiSnapCore/                  # 纯几何/模型/状态算法（Sendable、零副作用、全量单测）
│   ├── LayoutGeometry.swift       # AppKit↔Quartz 换算、Padding/Gap、负坐标多屏与最小尺寸校准
│   ├── SnapAction.swift           # 内置 19 个分屏动作与连按循环序列
│   ├── SnapZoneDetector.swift     # 热区检测、迟滞防抖与公共边缘停留计时
│   ├── CustomLayoutModel.swift    # 自定义分屏模板预设与热区命中引擎
│   ├── ModifierDragModel.swift    # 修饰键匹配与九宫格缩放几何
│   ├── WorkspaceModel.swift       # 工作区预设与多屏捕获/回落匹配
│   ├── WindowHistoryStore.swift   # Undo Snap 原始尺寸栈与 LRU 淘汰
│   ├── ShortcutModel.swift        # KeyCombo、跨模块冲突去重与 AppSettingsStore
│   ├── VersionComparator.swift    # 语义版本比较与 HTTPS Release 校验
│   └── L10n.swift                 # 零依赖中英双语本地化
└── LumiSnap/                      # 原生 AppKit UI 与系统服务层
    ├── AccessibilityWindowManager.swift  # AXUIElement 窗口操控 + Electron 修复 + 后台窗口命中
    ├── DragSnapMonitor.swift      # 被动 .listenOnly CGEventTap 拖拽吸附 + 自定义网格 + 修饰键移缩
    ├── SystemTiling.swift         # 只读检查 macOS 平铺手势及冲突提示
    ├── SnapPreviewOverlay.swift   # 无焦点暗色毛玻璃落点预览 & 自定义布局网格浮窗
    ├── WorkspaceOrchestrator.swift# 一键抓取当前桌面 & 自动启动恢复工作区
    ├── GlobalHotkeyManager.swift  # Carbon 全局热键（内置动作 + 自定义区域 + 工作区）
    ├── SettingsWindow.swift       # Apple 系统设置风格毛玻璃侧边栏偏好窗口
    ├── AppDelegate.swift          # 单实例保护、隐式 mainMenu、原生右对齐菜单栏
    └── ...
```

---

## 隐私说明

- **本地处理**：匹配窗口时可能读取标题作为备用标识。窗口信息留在本机，无遥测或云端同步。
- **权限最小化**：仅申请 macOS「辅助功能」权限用于读写窗口位置/尺寸与响应拖拽热区，不申请屏幕录制或文件磁盘访问权限；仅在用户主动点击「检查更新」时访问 GitHub Releases API。

## 开源协议

基于 [MIT License](LICENSE) 开源。

## PikeCode 的其他 Mac 工具

- [LumiShot](https://github.com/pikecode/LumiShot) · 截图、标注、文字识别与录屏
- [LumiBar](https://github.com/pikecode/LumiBar) · 整理和搜索菜单栏图标
- [LumiRest](https://github.com/pikecode/LumiRest) · 定时休息与远眺提醒
