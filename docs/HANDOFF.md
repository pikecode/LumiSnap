# LumiSnap 开发交接

## 1. 当前状态（2027-01-01）

| 项目 | 状态 |
| --- | --- |
| 当前版本 | `v1.0.1`，版本号以仓库根目录 `VERSION` 为准 |
| 发布入口 | [v1.0.1](https://github.com/pikecode/LumiSnap/releases/tag/v1.0.1) · [Homebrew 配方](https://github.com/pikecode/homebrew-tap/blob/main/Casks/lumisnap.rb) |
| 应用标识 | `com.pikecode.LumiSnap` |
| Git 作者 | `pikecode <pikecode@users.noreply.github.com>` |
| 构建环境 | macOS 14+、Xcode 15.3+、Swift 5.10+，零第三方依赖 |
| 本地验证 | macOS 15.7.3、Xcode 26.3、Swift 6.2.4。原生 arm64 和 Rosetta x86_64 各通过 41 项 XCTest |
| 持续集成 | [CI 运行记录](https://github.com/pikecode/LumiSnap/actions/workflows/ci.yml)覆盖 macOS 15、15 Intel 和 26。请按提交核对结果 |
| 待验证 | 双屏交互、macOS 14 和 26 真机、Intel 真机。可选的 Developer ID 签名与公证流程尚未实测 |

### v1.0.1 本地验收

本轮代码变更在 `6f99878`，双语说明在 `742a087`。`92f1666` 增加默认临时签名发版与可选 Apple 公证。本机仅接一块显示器。多屏自动化测试使用模拟屏幕布局，Rosetta 测试使用转译环境。

| 检查 | 结果 |
| --- | --- |
| 窗口落位 | 可用区域从 x = 0 开始、宽 1920 pt、间距为零时，左右半屏各为 960 pt。若窗口实际宽度为 715 pt，贴右后的起点为 1205 pt |
| 跨屏吸附 | 已测试负坐标、上下排列、错位屏幕、接缝停留与外边缘响应 |
| 界面 | 已检查 6 个设置页的浅色和深色快照。菜单结构、内置动作图标与系统平铺偏好测试通过 |
| 本地测试包 | 用 `742a087` 的干净副本构建并只读挂载 Universal DMG。两个架构的最低系统版本均为 14.0。应用版本、临时签名完整性、映像和 SHA-256 校验通过 |

### 真机回归清单

记录系统版本、显示器排列和测试应用。使用测试窗口与临时工作区，结束后恢复原设置。

- [ ] 确认辅助功能权限生效。核对左右半屏、限宽窗口贴右、外边距和还原操作。
- [ ] 左右及上下跨屏时快速穿过接缝，确认预览不闪烁。停留约 150 毫秒后松开应吸附，独立外边缘应立即响应。
- [ ] 测试 Esc 取消、切换自定义网格和修饰键移缩，确认旧的接缝预览不会再次出现。
- [ ] 恢复双屏工作区，断开副屏后再恢复，确认窗口回落到主屏可见区域。
- [ ] macOS 15 及以上核对系统平铺提示。暂停拖拽吸附后，确认全局快捷键仍然可用。
- [ ] 在 macOS 14 核对四角图标和菜单栏备用图标，在较新系统核对三窗格图标。

### 已完成的 v1.0.0 里程碑提交历史

- `30a8146` — **Phase 1 (MVP 核心闭环)**：核心几何引擎、19 个内置分屏动作、拖拽贴边吸附 + 毛玻璃落点预览、Carbon 全局快捷键、Padding/Gap、应用黑名单、Apple 风格菜单栏与侧边栏设置窗
- `54b5a7e` — **Phase 2 (高阶效率能力)**：自定义分屏布局模板与拖拽网格浮窗、修饰键任意位置移动（`⌃⌥`）与九宫格缩放（`⌃⌥⇧`）、一键工作区抓取与恢复
- `3a7be85` / Tag `v1.0.0` — **Phase 3 (开源文档与发版流水线)**：三屏/叠放/接缝/Dock/重启持久化回归测试、中英文档（`README.md`/`README_EN.md`/`CHANGELOG.md`/`CONTRIBUTING.md`/`SECURITY.md`）、GitHub Actions `ci.yml` & `release.yml`、Universal DMG 验证与正式发版

---

## 2. 新电脑环境搭建与常用命令

### 2.1 克隆与配置 Git 作者

```bash
git clone git@github.com:pikecode/LumiSnap.git
cd LumiSnap
git config user.name "pikecode"
git config user.email "pikecode@users.noreply.github.com"
```

> **注意**：
> 1. 优先使用 **SSH 远程地址**（`git@github.com:pikecode/LumiSnap.git`），HTTPS OAuth Token 若无 `workflow` scope 会被 GitHub 拒绝推送 `.github/workflows/` 修改。
> 2. 若本机 Shell 环境变量中设置了 `GIT_AUTHOR_NAME` / `GIT_COMMITTER_NAME`，提交时记得用 `env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL git commit ...`，避免污染作者信息。

### 2.2 开发、测试、UI 截图复核与打包命令

```bash
# 运行全部单元测试与 AppKit 集成测试
swift test

# 在已安装 Rosetta 的 Apple Silicon Mac 上补测 Intel 架构
arch -x86_64 /usr/bin/swift test --arch x86_64

# 运行测试并导出全部 6 个偏好设置页的浅色/深色 PNG 截图用于肉眼复核布局
mkdir -p /tmp/lumisnap-ui
LUMISNAP_RENDER_SNAPSHOTS_DIR=/tmp/lumisnap-ui swift test

# 构建当前架构 Release 并直接安装到 /Applications/LumiSnap.app
./scripts/bundle.sh --install

# 构建 Universal Binary (arm64 + x86_64) + DMG + SHA-256（用于发版前本地验证）
./scripts/bundle.sh --universal --dmg
lipo dist/LumiSnap.app/Contents/MacOS/LumiSnap -verify_arch arm64 x86_64
```

首次在新 Mac 运行 `/Applications/LumiSnap.app` 时，需在「**系统设置 → 隐私与安全性 → 辅助功能**」中勾选 `LumiSnap`，授权后拖拽监听会自动激活。

---

## 3. 代码架构与文件地图

```text
LumiSnap/
├── Package.swift                             # swift-tools-version: 5.10, macOS 14.0+, 零第三方依赖
├── VERSION                                   # 单一版本事实来源（当前 1.0.1）
├── CHANGELOG.md                              # 发版流水线会自动提取对应 ## [vX.Y.Z] 段落
├── README.md / README_EN.md / CONTRIBUTING.md / SECURITY.md / LICENSE
├── .github/workflows/
│   ├── ci.yml                                # main push/PR: swift test + release build
│   └── release.yml                           # tag v*: 版本校验、测试、临时签名或 Developer ID 签名及公证、校验和、GitHub Release
├── scripts/
│   ├── bundle.sh                             # --universal / --dmg / --install / --notarize
│   └── generate_icon.swift                   # 程序化生成 AppIcon.icns（蓝青渐变分屏图标）
├── Sources/
│   ├── LumiSnapCore/                         # 纯算法/几何/模型（Sendable，零 UI 副作用）
│   │   ├── LayoutGeometry.swift              # AppKit↔Quartz 换算、CSS-Grid 式 Padding/Gap、负坐标多屏、跨屏映射、最小尺寸防溢出
│   │   ├── SnapAction.swift                  # 19 个内置分屏动作、默认快捷键、连按循环序列（1/2→2/3→1/3）
│   │   ├── SnapZoneDetector.swift            # 四边/四角/底边（下半屏或三等分）热区命中 + 迟滞防抖（enter 14pt / exit 28pt）
│   │   ├── CustomLayoutModel.swift           # 4 套内置自定义模板（30/70、65/35、1:2:1、60/40）+ CustomLayoutHitTester
│   │   ├── ModifierDragModel.swift           # 修饰键组合精确匹配 + 九宫格缩放锚点与防翻转几何计算
│   │   ├── WorkspaceModel.swift              # 工作区模型 + WorkspaceMatcher（捕获当前窗口与断屏回落解析）
│   │   ├── WindowHistoryStore.swift          # Undo Snap 原始尺寸栈（连续分屏保留最初 Frame）+ LRU 200 上限
│   │   ├── ShortcutModel.swift               # KeyCombo、AppSettingsStore（UserDefaults 持久化 + 跨三域快捷键自动去重）
│   │   ├── VersionComparator.swift           # 语义版本比较 + HTTPS GitHub 白名单校验
│   │   └── L10n.swift                        # 零依赖中英双语本地化（key: lumisnap.appLanguage）
│   └── LumiSnap/                             # 原生 AppKit UI 与系统控制层
│       ├── main.swift                        # MainActor.assumeIsolated 入口
│       ├── AppDelegate.swift                 # 单实例保护、隐式 mainMenu、原生右对齐菜单栏（含自定义布局/工作区/一键忽略前台）
│       ├── AccessibilityWindowManager.swift  # AXUIElement 控制、Electron 修复、跨屏四步法、后台窗口命中、全桌面窗口枚举
│       ├── DragSnapMonitor.swift             # 被动 .listenOnly CGEventTap：拖拽贴边 + 拖拽修饰键网格 + 修饰键移缩（8pt 死区）
│       ├── SystemTiling.swift                # 检查系统平铺偏好，提供冲突处理入口
│       ├── SnapPreviewOverlay.swift          # 无焦点暗色毛玻璃单区预览 + 自定义多区网格浮窗（遵循减弱动态效果）
│       ├── WorkspaceOrchestrator.swift       # 一键抓取当前桌面 + 批量排版（支持自动启动未运行应用并等待窗口就绪）
│       ├── GlobalHotkeyManager.swift         # Carbon RegisterEventHotKey（内置 101+ / 自定义区域 1000+ / 工作区 2000+）+ 冲突追踪
│       ├── SettingsWindow.swift              # Apple Sonoma/Sequoia 毛玻璃侧边栏 6 页偏好设置窗（通用/快捷键/吸附与移缩/自定义布局/工作区/排除与权限）
│       ├── HUDToast.swift                    # 暗色锁定毛玻璃轻提示胶囊
│       ├── PermissionManager.swift           # 辅助功能权限检查/请求/置顶引导弹窗
│       ├── LaunchAtLoginManager.swift        # SMAppService + LaunchAgent plist 自动兜底
│       └── UpdateChecker.swift               # GitHub Releases 检查更新（xctest 下安全回退 VERSION）
└── Tests/
    ├── LumiSnapTests/                        # 核心单测（LayoutGeometry/SnapZoneDetector/StoreAndModel/Phase2Engine/RegressionEdgeCases）
    └── LumiSnapAppTests/                     # AppKit 菜单、6 页设置窗浅色/深色布局与快照导出、预览浮窗测试
```

---

## 4. 必须遵守的架构红线与实战避坑（避免走回头路）

1. **多屏坐标系红线**：
   - AppKit 全局坐标原点在主屏左下角（Y 向上），Quartz / `AXUIElement` / `CGEvent` 原点在主屏左上角（Y 向下）。
   - 永远通过 `LayoutGeometry.primaryDisplayHeight(from:)` 按 `frame.origin == .zero` 找主屏高度，**绝不假设 `screens.first` 是主屏或坐标非负**（实测环境存在左侧负坐标副屏 `-2048..0`）。
2. **`AXUIElement` 与 `CGEventTap` 稳定性红线**：
   - Chrome / VS Code / Slack / Electron 必须在操控窗口前临时关闭 `AXEnhancedUserInterface`，结束后恢复（跨屏/单次吸附在 `applyQuartzFrame` 中处理；修饰键连续移缩在 `beginInteractiveSession` / `endInteractiveSession` 中成对处理）。
   - 跨不同分辨率显示器移动必须执行 `Size(不超目标) → Position → Size(最终) → Position → 回读校准防溢出`。
   - `DragSnapMonitor` 必须保持 `.listenOnly`（绝不拦截卡死系统鼠标），修饰键移缩必须保留 **8pt 光标移动死区** 防止按 `⌃⌥←` 等快捷键时误拖动窗口；拖拽释放后保留约 `18ms` 延迟避免被 WindowServer 尾帧覆盖。
3. **AppKit UI 与 Apple HIG 红线**：
   - **垂直 `NSStackView` 避坑**：AppKit 中 `NSStackView.Alignment` 没有 `.width` 语义（`.width` 会误对齐到右侧），纵向栈必须用 `alignment = .leading` + `addFullWidth(_:to:)` 显式等宽约束。
   - **分隔线避坑**：禁止零高度 `NSBox(boxType: .separator)`，统一用 `DynamicSurfaceView` + `heightAnchor == 1`。
   - **状态图标与菜单**：禁用 Emoji 充当状态图标（用 SF Symbols + `PermissionStatusPill`）；菜单栏坚持 `NSMenuItem.sectionHeader` + 原生 `keyEquivalent` 右对齐；隐式 `NSApp.mainMenu` 保持 `Edit`/`Window` 原生快捷键可用；弹窗前务必 `NSApp.activate(ignoringOtherApps: true)` + `alert.window.level = .floating`。
   - **UI 视觉复核**：凡改动 `SettingsWindow.swift`，务必用 `LUMISNAP_RENDER_SNAPSHOTS_DIR=/tmp/lumisnap-ui swift test` 渲染浅色/深色 PNG 肉眼复核后再交付。
4. **测试与发版规范**：
   - 新增偏好设置单测必须使用隔离 `UserDefaults(suiteName:)` 并 `defer { removePersistentDomain }`。
   - 推送主分支会触发 CI。发布前按[贡献指南](../CONTRIBUTING.md#发布检查)完成真机检查、签名配置和版本核对，再推送带注释的版本标签。默认用 `CODESIGN_IDENTITY=-` 构建临时签名版。仅当仓库变量 `LUMISNAP_SIGNING=notarized` 时才要求 Developer ID 和 Apple 公证。

## 5. v1.1 候选方向

1. **纯鼠标单手触发自定义布局网格**：拖拽窗口到屏幕顶部居中浮条时展开多套布局缩略图，无需左手按 `⌥ Option` 也能直接拖入自定义模板。
2. **工作区规则可视化编辑与预览**：在「工作区」设置页支持单条规则的区域快捷下拉（左半屏/右半屏/左 2/3/最大化等）与工作区多屏缩略图预览。
3. **配置 JSON 导入 / 导出**：一键导出与导入快捷键、间距、黑名单、自定义布局模板和工作区预设，方便多台 Mac 之间快速同步。
4. **拖拽灵敏度与快捷微调**：增加边缘触发灵敏度滑块（`8–24 pt`）以及「窗口放大 / 缩小 10%」全局快捷键。
