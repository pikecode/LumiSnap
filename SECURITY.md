# 安全反馈

如果你发现了可能绕过系统权限、造成敏感信息泄露或异常操控非目标应用窗口的安全问题，请优先查看 [LumiSnap Security 页面](https://github.com/pikecode/LumiSnap/security) 是否开放私密漏洞报告入口。若暂未开放，请在 Issue 中仅请求维护者提供私密联系渠道，避免公开复现细节。

报告时请尽量提供：
- LumiSnap 版本号与 macOS 系统版本
- 触发条件、受影响模块及最小复现步骤
- 请勿在公开记录中附带个人隐私截图或敏感业务窗口内容

LumiSnap 通过辅助功能 API 读取和调整窗口几何信息。系统窗口编号不可用时，应用可使用窗口标题作为内存中的备用标识。工作区以应用标识、显示器和相对位置等规则保存在本机。macOS 15 及以上版本还会只读检查系统平铺偏好。应用不上传窗口内容或配置。用户主动检查更新时会访问 GitHub Releases API。

请从 [GitHub Releases](https://github.com/pikecode/LumiSnap/releases) 获取安装包并核对校验值。默认发行版使用临时签名，未经 Apple 公证，更新后可能需要重新授予辅助功能权限。请以对应版本的发行说明为准。SHA-256 用于核对文件完整性，临时签名无法验证发布者身份。如果校验失败、提示已损坏或检测到恶意软件，请停止安装。详见 [Apple 安全指引](https://support.apple.com/zh-cn/102445)。
