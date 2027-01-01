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

1. 确认 `VERSION` 为三段语义版本号，Git 标签为同版本的 `v主版本.次版本.修订号`，并在 `CHANGELOG.md` 中添加对应的 `## [vX.Y.Z]` 章节。发布当天请把该章节的「未发布」改为实际发布日期。
2. 执行 `./scripts/bundle.sh --universal --dmg`，检查 `dist/` 中的 `.dmg` 与 `.sha256` 校验结果，并运行 `lipo dist/LumiSnap.app/Contents/MacOS/LumiSnap -verify_arch arm64 x86_64`。
3. 按[真机回归清单](docs/HANDOFF.md#真机回归清单)验证双屏交互。推送 `main` 后，核对[各平台 CI](.github/workflows/ci.yml)在目标提交上的测试和 Release 构建结果。
4. 核对[签名方式](#签名与公证)和远端标签，确认没有同名标签或发行版。正式发布时在已验证的提交上创建并推送带注释的版本标签，这会触发[发布工作流](.github/workflows/release.yml)。手动运行该工作流也会尝试发布。
5. 从 GitHub Release 下载最终 DMG 和同名校验文件，在下载目录执行 `shasum -a 256 -c LumiSnap-x.y.z-universal.dmg.sha256`，将 `x.y.z` 换成发布版本。公证票据装订会改变映像，校验值以最终附件为准。

6. 核验公开附件后，更新 [Homebrew 配方](https://github.com/pikecode/homebrew-tap/blob/main/Casks/lumisnap.rb)的版本和 SHA-256。只使用从 GitHub Release 下载的正式附件，勿用本机测试包的校验值。

## 签名与公证

发布流程按仓库 Actions 变量 `LUMISNAP_SIGNING` 选择签名方式。未设置或值为 `adhoc` 时使用临时签名，无需 Apple 账号或签名凭据。设置为 `notarized` 时启用 Developer ID 签名和 Apple 公证。其他值会中止发布。两种模式都会核对通用架构、签名完整性、映像和最终 SHA-256，并在发行说明中标记签名状态。

本机可用 `CODESIGN_IDENTITY=- ./scripts/bundle.sh --universal --dmg` 复现默认发布模式。临时签名无法验证开发者身份。应用更新后可能需要重新授权辅助功能。日常安装用 `./scripts/bundle.sh --install`，可用 `CODESIGN_IDENTITY` 指定钥匙串中的签名身份。

### 可选的 Apple 公证

启用公证需准备带私钥的 **Developer ID Application** 证书及 Apple 公证凭据。将证书导入钥匙串后，首次在终端交互式配置公证凭据。切勿把私钥或密码写进仓库。

```bash
xcrun notarytool store-credentials LumiSnap
NOTARY_PROFILE=LumiSnap ./scripts/bundle.sh --universal --notarize
```

GitHub Actions 的 `Release LumiSnap` 需要在仓库 Actions Secrets 中配置以下值。

| 名称 | 用途 |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | 包含证书和私钥的加密 .p12 文件的 Base64 内容 |
| `DEVELOPER_ID_P12_PASSWORD` | .p12 的导出密码 |
| `APPLE_ID` | Apple 开发者账号 |
| `APPLE_TEAM_ID` | 与签名身份匹配的团队 ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | Apple 账号的 App 专用密码 |

公证模式使用临时钥匙串。缺少凭据或公证失败时中止发布，不会自动改用临时签名。只有签名、Apple 公证、票据装订、Gatekeeper 评估及 SHA-256 校验成功后才会发布。公证失败时可用 `xcrun notarytool log <提交ID> --keychain-profile LumiSnap` 查看本地提交记录。
