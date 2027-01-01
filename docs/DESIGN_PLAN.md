# LumiSnap — 产品与技术架构设计规划

> **产品定位**：免费开源、100% 本地离线的 macOS 原生窗口分屏与桌面排版工具（Lumi 系列成员，延续 `LumiBar` / `LumiRest` / `LumiShot` 的工程规范与 Apple 原生设计美学）。  
> **对标标杆**：Magnet + Rectangle Pro（轻量全能、响应零延迟、真·Apple HIG 质感）。

---

## 1. 项目基础信息

| 项 | 约定值 |
| :--- | :--- |
| 项目名称 | `LumiSnap` |
| 当前实现与发布状态 | [开发交接](HANDOFF.md) · [更新日志](../CHANGELOG.md) |
| Bundle ID | `com.pikecode.LumiSnap` |
| Git 作者 | `pikecode <pikecode@users.noreply.github.com>` |
| 协议 | MIT License |
| 系统要求 | macOS 14.0+（Universal Binary：`arm64` + `x86_64`） |
| 技术栈 | 纯 Swift 5.10 + 原生 AppKit + Accessibility (`AXUIElement`) + `CGEventTap` + Carbon `RegisterEventHotKey` + `SMAppService`（**零第三方依赖**） |
| 目标体积 | Release `.dmg` ≈ 2–3 MB，常驻内存极低 |
| 多屏设计参考 | 双 4K Retina 外接屏布局 `Screen 0 (0, 0, 2048×1152 @2x)` + `Screen 1 (-2048, 0, 2048×1152 @2x)`。重点验证左侧负坐标与跨屏移动。本轮测试环境和结果见[开发交接](HANDOFF.md) |

---

## 2. 已确认的 v1.0 完整功能需求（6 大核心模块）

### 模块一：拖拽贴边吸附 + 原生毛玻璃落点预览
- 拖动任意应用窗口靠近屏幕四边或四角时，自动识别吸附热区并显示**无焦点原生毛玻璃落点预览框**（带平滑过渡，遵循系统「减弱动态效果」）。
- 内置基础热区：
  - **顶部边缘**：最大化（占满可用区域 `visibleFrame`）
  - **左右边缘**：左半屏 / 右半屏（支持靠近上下 1/3 时触发三分或四分，且带迟滞防抖避免临界抖动）
  - **四角**：左上 / 右上 / 左下 / 右下 `1/4`
  - **底部边缘**：底半屏或三等分（左 1/3、中 1/3、右 1/3）
- 松手即精确吸附到预览区域；按 `ESC` 或拖离边缘可取消本次吸附。
- **拖拽自定义热区**：拖拽窗口时按住指定修饰键（如 `⌥` 或 `⇧`）或拖到屏幕顶部触发条，显示当前屏幕的自定义网格热区供直接拖入。

### 模块二：全套可自定义全局快捷键
- 基于 Carbon `RegisterEventHotKey`（低延迟、全局生效），并内置快捷键冲突主动检测（设置页红色状态胶囊提示）。
- 默认支持并全部可自定义 / 清除 / 恢复默认：
  - **二分**：左半屏、右半屏、上半屏、下半屏
  - **四分**：左上、右上、左下、右下 `1/4`
  - **三分**：左 `1/3`、中 `1/3`、右 `1/3`、左 `2/3`、右 `2/3`
  - **常用动作**：最大化、近似最大化（Almost Maximize，四周留白）、居中（保持当前尺寸或预设比例）、**还原分屏前尺寸与位置（Undo Snap）**
  - **多显示器**：移动到下一显示器 / 上一显示器（保持相对屏幕比例，跨不同分辨率屏幕也能自然缩放）
- 同一快捷键连续按多次可支持循环切换比例（可选开关，如连按左半屏在 `1/2 → 2/3 → 1/3` 循环）。

### 模块三：窗口外边距 / 间隙调节（Gap）与黑白名单
- **窗口间隙配置**：
  - `outerPadding`（屏幕四周外边距，`0–24 pt`）
  - `innerGap`（相邻窗口间隙，`0–24 pt`）
  - 单窗口最大化时支持勾选「最大化时忽略外边距」或统一保留呼吸感。
- **应用黑名单（排除列表）**：
  - 支持从正在运行的应用或 `/Applications` 中选择添加/移除忽略应用（跳过全屏游戏、浮窗工具、不支持缩放的特殊面板）。
  - 自动跳过系统桌面、Dock、菜单栏、无标题/不可调尺寸的 Dialog 与 Popover。

### 模块四：自定义分屏布局模板 / 热区（Custom Snap Layouts）
- 内置高频模板：`30% / 70%`、`65% / 35%`、超宽屏/4K 三栏 `1:2:1`（`25% / 50% / 25%`）、主辅 `2×2` 等。
- 支持用户在设置页可视化新增/编辑自定义区域（归一化坐标 `x, y, width, height ∈ [0, 1]`），支持：
  - 为自定义区域绑定独立全局快捷键；
  - 在拖拽窗口按住修饰键时以可视化网格热区呈现，悬停即高亮并展示毛玻璃落点预览。

### 模块五：一键工作区布局（Workspace Layouts）
- 支持创建多个工作场景（如「编码模式」「文档模式」「会议模式」）。
- 每个工作区包含若干条规则：`App Bundle ID` + `目标显示器（主屏/副屏/DisplayID）` + `目标分屏区域（内置动作或自定义归一化矩形）` + `若未运行是否自动启动`。
- **一键抓取当前桌面布局**：点击「从当前桌面创建工作区」，自动采集当前所有可见标准窗口的 Bundle ID、所在屏幕与相对位置，一键生成可编辑的工作区预设。
- 菜单栏支持一键切换工作区，也可为工作区绑定全局快捷键。

### 模块六：修饰键任意位置拖拽移动 & 缩放（Modifier Move / Resize）
- 无需精准瞄准标题栏或 1px 窗口边缘：
  - 按住移动修饰键（默认 `⌃⌥`，可自定义/关闭）并在任意窗口内部移动鼠标（或左键拖动），即可实时平滑拖动该窗口（即使窗口在后台也支持直接操作）。
  - 按住缩放修饰键（默认 `⌃⌥⇧`，可自定义/关闭）在窗口任意位置拖动，根据鼠标所在象限（九宫格/四象限）自然拉伸对应边缘/角落。
- 移动过程中可无缝联动贴边吸附与毛玻璃预览。

---

## 3. 核心架构与目录规划

遵循 `LumiShot` 经过验证的「可单测 Core + 原生 AppKit UI」分层架构：

```text
LumiSnap/
├── Package.swift                      # swift-tools-version: 5.10, macOS 14.0+
├── VERSION                            # 唯一版本号来源
├── CHANGELOG.md
├── LICENSE                            # MIT
├── README.md / README_EN.md
├── CONTRIBUTING.md / SECURITY.md
├── .github/workflows/
│   ├── ci.yml                         # swift test + release build
│   └── release.yml                    # tag v* 构建、签名、可选公证并发布 Universal DMG 和 SHA-256
├── scripts/
│   ├── bundle.sh                      # --universal / --dmg / --install / --notarize
│   └── generate_icon.swift            # 程序化绘制高质感 AppIcon.icns
├── Sources/
│   ├── LumiSnapCore/                  # 纯算法/几何/模型（Sendable、零副作用、全量单测）
│   │   ├── LayoutGeometry.swift       # 坐标换算、Padding/Gap 计算、多屏负坐标与跨屏映射
│   │   ├── SnapAction.swift           # 内置分屏动作、归一化矩形、循环比例逻辑
│   │   ├── SnapZoneDetector.swift     # 边缘/角落/自定义热区命中算法 + 迟滞防抖
│   │   ├── WindowHistoryStore.swift   # 窗口原始 Frame 历史栈（Undo Snap）
│   │   ├── CustomLayoutModel.swift    # 自定义分屏模板与网格数据模型
│   │   ├── WorkspaceModel.swift       # 工作区预设与窗口匹配规则
│   │   ├── ShortcutModel.swift        # KeyCombo + menuKeyEquivalent + AppSettingsStore
│   │   ├── VersionComparator.swift    # 语义版本比较 + HTTPS Release 白名单
│   │   └── L10n.swift                 # 零依赖中英双语本地化
│   └── LumiSnap/                      # 原生 AppKit + AXUIElement + CGEventTap
│       ├── main.swift                 # MainActor.assumeIsolated 启动入口
│       ├── AppDelegate.swift          # 单实例保护、隐式 mainMenu、原生右对齐菜单栏
│       ├── PermissionManager.swift    # 辅助功能权限检查/请求/置顶引导
│       ├── AccessibilityWindowManager.swift  # AXUIElement 封装、Electron 修复、最小尺寸校准
│       ├── DragSnapMonitor.swift      # CGEventTap 拖拽贴边监听 + 修饰键移动/缩放
│       ├── SnapPreviewOverlay.swift   # 无焦点毛玻璃落点预览窗 & 自定义网格热区浮窗
│       ├── WorkspaceOrchestrator.swift# 一键抓取当前桌面 & 批量排版工作区
│       ├── GlobalHotkeyManager.swift  # Carbon RegisterEventHotKey + 冲突检测
│       ├── SettingsWindow.swift       # Apple 系统设置毛玻璃侧边栏偏好窗口
│       ├── HUDToast.swift             # 语义着色悬浮提示胶囊
│       ├── LaunchAtLoginManager.swift # SMAppService + LaunchAgent 兜底
│       └── UpdateChecker.swift        # GitHub Releases 更新检查
└── Tests/
    ├── LumiSnapTests/                 # 核心算法与几何单测（建议直接用 XCTest，统一 swift test）
    └── LumiSnapAppTests/              # AppKit 窗口、设置页、快捷键与菜单回归测试
```

---

## 4. 关键技术规范与避坑清单（来自 LumiShot 实战沉淀）

1. **坐标系严格统一（重中之重）**：
   - AppKit 全局坐标：原点在主屏左下角，Y 向上；
   - Quartz / `AXUIElement` / `CGEvent` 坐标：原点在主屏左上角，Y 向下；
   - **用户实测环境有副屏在左侧（`x = -2048`）**，所有转换必须基于主屏（`frame.origin == .zero`）的高度 `primaryHeight` 计算，绝不能假设 `x >= 0` 或 `screens.first` 就是主屏。
2. **`AXUIElement` 窗口操控稳定性**：
   - **Chrome / VS Code / Electron / Slack 修复**：移动/缩放前检查目标 App 的 `AXEnhancedUserInterface` 属性，若为 `true` 则先临时置为 `false`，完成 `Position → Size → Position` 三步设置后再恢复 `true`（否则窗口会慢动作或偏移）。
   - **跨屏尺寸跳变处理**：跨不同大小屏幕移动窗口时，必须执行 `Size(不超目标屏) → Position → Size(最终目标) → Position → 回读校准`，防止 macOS 边界约束把窗口卡回原屏。
   - **最小窗口尺寸校正**：设置完后回读实际 `AXSize`，若窗口因最小宽高限制超出屏幕右/下边界，自动向内修正 `AXPosition` 确保不溢出屏幕外。
3. **AppKit UI 与 Apple HIG 质感红线（必守）**：
   - **隐式 `NSApp.mainMenu`**：纯代码启动必须配置 `Edit`（`⌘C/V/X/A/Z/⇧Z`）与 `Window`（`⌘W/⌘M`）菜单，确保所有输入框与窗口快捷键原生可用。
   - **菜单栏**：必须使用 `NSMenuItem.sectionHeader(title:)` 分组、`KeyCombo.menuKeyEquivalent` 原生右对齐快捷键、统一字重 SF Symbols（禁止用空格拼接假对齐）。
   - **偏好设置窗口**：采用 `.fullSizeContentView` + 透明标题栏 + 左侧 `.sidebar` 毛玻璃导航栏（彩色圆角 SF Symbol 徽标、强调色选中胶囊）+ 右侧分组内嵌卡片（原生 `NSSwitch` + 等宽 `NSSegmentedControl` + 固定列宽 Keycap 录制胶囊，**禁用 Emoji 充当状态图标**）；打开时先完成布局定位，不做 `window.frame` 位移动画防止抽动。
   - **分隔线避坑**：禁止对零尺寸 `NSBox(boxType: .separator)` 漏设 `heightAnchor == 1`（否则 AppKit 误判为竖线撑爆布局）；统一使用 `DynamicSurfaceView` 并在 `updateLayer()` 中响应深浅色切换。
   - **HUD / 浮窗深色锁定**：悬浮预览与提示条锁定 `.darkAqua` 外观 + `masksToBounds = true`，确保浅色/深色桌面上都清晰锐利。
   - **弹窗置顶**：常驻菜单栏应用（`LSUIElement = true`）所有 `NSAlert` 弹窗前必须 `NSApp.activate(ignoringOtherApps: true)` + `alert.window.level = .floating`。
4. **测试与工程质量**：
   - 所有单元测试统一纳入 `swift test`（无需拆成两个命令）；
   - `LumiSnapCore` 所有值类型默认标注 `Sendable`，保持 0 编译警告；
   - 重要 UI 面板改动后渲染浅色/深色 PNG 肉眼复核布局后再交付。

---

## 5. 分阶段开发里程碑

- **Phase 1 — MVP 核心闭环（先跑通日常主力体验）**
  1. 初始化 Git 仓库（author=`pikecode`）、`Package.swift`、`VERSION`、`.gitignore`、`scripts/bundle.sh`、`scripts/generate_icon.swift`
  2. 实现 `LumiSnapCore` 几何引擎、内置分屏动作、贴边检测、窗口历史栈与 `ShortcutModel` + 完整单元测试
  3. 实现 `AccessibilityWindowManager`（含 Electron 修复与多屏校准）+ `GlobalHotkeyManager`
  4. 实现 `DragSnapMonitor`（拖拽贴边）+ `SnapPreviewOverlay`（毛玻璃落点预览）
  5. 实现 Apple 风格菜单栏 + 侧边栏偏好设置窗（通用 / 快捷键 / 吸附与间距 / 排除应用与权限）
  6. 打包安装 `/Applications/LumiSnap.app` 进行第一轮真机体验
- **Phase 2 — 高阶效率能力**
  1. 自定义分屏布局模板编辑器 + 拖拽修饰键网格热区
  2. 修饰键任意位置移动 & 缩放窗口（`⌃⌥` / `⌃⌥⇧`）
  3. 一键工作区布局（抓取当前桌面 + 菜单栏/快捷键一键切换恢复）
- **Phase 3 — 完善、文档与开源发版**
  1. 多屏负坐标、Electron/Chrome、黑名单、重启恢复专项验证与回归测试
  2. 完善中英文 `README.md` / `README_EN.md`、`CHANGELOG.md`、`CONTRIBUTING.md`、`SECURITY.md`
  3. 配置 `.github/workflows/ci.yml` 与 `release.yml`，构建并验证 `LumiSnap-1.0.0-universal.dmg` + `.sha256`
