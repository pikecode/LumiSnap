# LumiSnap 开发交接与启动指南

> 新会话在 `/Users/peakom/work/LumiSnap` 打开后，先阅读本文件与 `docs/DESIGN_PLAN.md`，无需重复讨论产品方向，可直接按 Phase 1 开始搭建与实现。

## 当前状态

- 项目目录 `/Users/peakom/work/LumiSnap` 已创建，尚未初始化 Git 与代码骨架。
- 产品定位与 v1.0 需求已与用户全部确认完成，详见 `docs/DESIGN_PLAN.md`。
- Git 提交作者请统一设置为：`pikecode <pikecode@users.noreply.github.com>`（与同级项目 `LumiShot`、`LumiBar`、`LumiRest` 保持一致）。

## 已确认的关键决策

1. **产品命名与定位**：`LumiSnap`（`com.pikecode.LumiSnap`），轻量全能型 macOS 原生分屏工具（对标 Magnet + Rectangle Pro）。
2. **v1.0 核心范围（全部确认纳入）**：
   - 拖拽窗口贴边吸附 + 原生毛玻璃落点预览
   - 全套可自定义快捷键（二分/三分/四分/居中/最大化/还原/跨屏）
   - 窗口外边距 & 间隙调节（Gap）+ 黑名单应用排除
   - 自定义分屏布局模板与热区（如 30/70、三栏 1:2:1）
   - 一键工作区布局（支持一键抓取当前桌面布局与一键恢复）
   - 修饰键随时拖拽移动/缩放窗口（无需瞄准标题栏或 1px 边缘）
3. **视觉与交互基线**：
   - 严格遵循 macOS Sonoma / Sequoia 原生 HIG，延续同级项目 `/Users/peakom/work/LumiShot` 已验证的 Apple 系统设置毛玻璃侧边栏偏好窗口、原生右对齐快捷键菜单栏（`NSMenuItem.sectionHeader` + `keyEquivalent`）、Keycap 录制胶囊、SF Symbols 状态胶囊（不用 Emoji）与隐式 `NSApp.mainMenu`。
   - 开发时可直接参考 `/Users/peakom/work/LumiShot/Sources/LumiShot/SettingsWindow.swift`、`/Users/peakom/work/LumiShot/Sources/LumiShot/AppDelegate.swift` 与 `/Users/peakom/work/LumiShot/scripts/bundle.sh` 复用成熟组件风格与打包脚本模式。
4. **目标实测环境特征**：
   - macOS 15.8.3，双 4K Retina 显示器（主屏 `0..2048`，副屏在左侧 `-2048..0`），务必确保负坐标、多屏跨屏与 Electron/Chrome `AXEnhancedUserInterface` 兼容一次到位。

## 新窗口起步顺序

1. 读取 `docs/DESIGN_PLAN.md`，确认全部模块拆分与避坑清单。
2. 执行 **Phase 1** 搭建：初始化 git 与 Swift Package（`LumiSnapCore` + `LumiSnap` + `LumiSnapTests`）、核心几何与贴边检测引擎（含单测）、`AXUIElement` 窗口控制、拖拽吸附与毛玻璃预览、全套快捷键、Gap 与黑名单、Apple 风格菜单栏与设置窗口。
3. 通过 `swift test` 与 Release 构建后，用 `./scripts/bundle.sh --install` 安装 `/Applications/LumiSnap.app` 交付用户进行 Phase 1 真机体验，随后继续 Phase 2（自定义布局 + 修饰键移缩 + 一键工作区）。
