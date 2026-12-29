# 安全反馈

如果你发现了可能绕过系统权限、造成敏感信息泄露或异常操控非目标应用窗口的安全问题，请优先查看 [LumiSnap Security 页面](https://github.com/pikecode/LumiSnap/security) 是否开放私密漏洞报告入口。若暂未开放，请在 Issue 中仅请求维护者提供私密联系渠道，避免公开复现细节。

报告时请尽量提供：
- LumiSnap 版本号与 macOS 系统版本
- 触发条件、受影响模块及最小复现步骤
- 请勿在公开记录中附带个人隐私截图或敏感业务窗口内容

LumiSnap 为 100% 本地离线应用，仅使用 macOS 辅助功能 API 读写窗口几何信息，不采集或上传任何用户数据。所有本地配置均保存在标准 `UserDefaults`（`com.pikecode.LumiSnap`）中。
