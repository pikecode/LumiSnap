# 参与 LumiSnap 开发

## 本地运行

在 macOS 14 或更高版本上使用 Xcode 15.3+（Swift 5.10+）。执行 `swift run LumiSnap` 可从源码直接运行，不会覆盖 `/Applications/LumiSnap.app`。若已有实例在后台运行，请先从菜单栏退出。

## 模块分层与测试规范

- `Sources/LumiSnapCore/`：纯几何换算、热区检测、自定义布局、修饰键移缩、工作区匹配与持久化模型（所有值类型标注 `Sendable`，零 UI 副作用）。
- `Sources/LumiSnap/`：原生 AppKit UI、`AXUIElement` 窗口控制、`CGEventTap` 拖拽监听、Carbon 全局热键、工作区编排与系统权限管理。
- 界面文案统一通过 `L10n.tr(zh, en)` 维护中英双语。
- 单元测试放在 `Tests/LumiSnapTests/`，AppKit 窗口/菜单集成测试放在 `Tests/LumiSnapAppTests/`，所有偏好测试必须使用独立 `UserDefaults(suiteName:)` 避免污染真实配置。

```bash
swift test
swift build -c release --product LumiSnap
git diff --check
```

## 发布检查

1. 确认 `VERSION` 为三段语义版本号，Git 标签为同版本的 `v主版本.次版本.修订号`，并在 `CHANGELOG.md` 中添加对应的 `## [vX.Y.Z]` 章节。
2. 执行 `./scripts/bundle.sh --universal --dmg`，检查 `dist/` 中的 `.dmg` 与 `.sha256` 校验结果，并运行 `lipo dist/LumiSnap.app/Contents/MacOS/LumiSnap -verify_arch arm64 x86_64`。
3. 在真实多屏桌面环境核验辅助功能权限提示、拖拽贴边、自定义网格、修饰键移缩与工作区恢复后再推送发版标签。
