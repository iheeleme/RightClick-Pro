# RightClick Pro 复制路径修复与功能检查

2026-11-08，在当前 Mac 上完成。已安装版本：`0.2.0 (19)`，路径 `/Applications/RightClick Pro.app`。源码基于 `work` 目录的 `cut-fix` 分支，保留此前的剪切/粘贴行为。检查结果：96 项自动化测试、20 项已安装应用命令检查、46 项实际 XPC 集成断言通过。

## 故障与修复

**复制路径失效的直接原因是冷启动崩溃。** 主程序未运行时，Finder 将命令交给主程序；`SettingsViewModel.bootstrap()` 在 SwiftUI 初始化 `StateObject` 的过程中同步消费待执行命令，旧的命令协调器随即创建隐藏 `NSWindow` / `NSHostingController`，导致 SwiftUI AttributeGraph 重入并终止应用。命令尚未执行，所以剪贴板没有更新。

当天 19:34、19:35、19:38 及本次 22:49 的崩溃报告具有相同调用链。复现时，剪贴板仍是预设标记，待处理文件已消失，但没有生成命令快照。提前打开旧版主程序后，同一复制命令能够正常写入剪贴板，排除了该场景下 `pbcopy` 本身不可用的猜测。

修复包含：

- 后台命令只保留执行模型，不再创建隐藏窗口；运行结束或启动失败后释放模型，解决旧实现中隐藏窗口持续累积的问题。
- 配置启动完成后，在下一轮主队列消费待执行命令，避免初始化期间重入。
- 同一在途命令 ID 的重复派发不会重复执行。
- 修复命令变量重复替换：原先路径中的字面量 `{{currentDirectory}}` 或 `{{selectedPath}}` 会再次被替换，造成路径错误。现在只替换命令模板原文中的占位符，路径内容保留原样。此问题先通过失败测试复现，再验证修复通过。

## 检查覆盖

| 功能 | 验证方式与结果 |
| --- | --- |
| 复制路径 | 已安装应用的真实待处理请求 → 主程序 → XPC → `pbcopy`，用 `/usr/bin/pbpaste` 对照完整文本；冷启动、热启动、空白目录、单选、多选、工具栏上下文均通过 |
| 路径字符 | 中文、空格、单引号、美元符号、反引号、emoji、字面量模板标记均通过；连续十次多文件复制通过 |
| 命令模板 | Git Status、List Files、Print Working Directory 冷启动执行通过；自动化验证 stdout/stderr、UTF-8 分片、停止、超时、进程恢复和运行所有权 |
| 新建文件 | 文本、Markdown、JSON、gitignore、Swift 五种模板经真实 XPC 创建，逐字校验内容；重复创建均保留两份 |
| 常用目录 | 在隔离测试目录中，验证两个快捷目录的打开、复制、移动，以及同名冲突处理；未移动用户真实业务文件 |
| 剪切/粘贴 | 多选、粘贴回原目录不重命名、粘贴到右键文件夹、空剪切板、失败项目重试、拒绝文件作为目标、嵌套目录移动均通过 |
| 菜单 | 根菜单、分组、显示上下文、数量限制、启停、剪切板为空时隐藏粘贴、图标描述通过模型测试；扩展打包与 PlugInKit 注册验证通过 |
| 开发工具 | Terminal、Cursor 可解析且实际 XPC 启动调用成功；VS Code 未安装，返回明确缺失错误；其他工具启动规划通过现有测试 |
| 设置与持久化 | 模板新增/修改/删除后能实际执行、开发工具引用更新、菜单配置保存、目录启停与删除、密钥保存回滚、配置恢复通过 |
| 操作历史 | 真实成功/失败动作入库；自动化验证部分完成结果、历史保存失败和剪切状态保存失败 |
| 修复与权限 | 新版安装后的扩展自动注册、Finder 重启及扩展进程加载已发生；注册/启用/重启失败分支通过测试；权限提示接口通过 |
| 检查更新 | 应用所用 GitHub latest-release 接口返回 HTTP 200，可解析正式版本 `v0.2.0`；版本比较测试通过 |

验证范围限制：Finder 右键菜单没有完成逐项鼠标点击验收，辅助功能 `AXShowMenu` 调用未能稳定显示菜单，当前终端也没有屏幕录制权限。菜单行为通过模型测试，执行行为通过已安装应用的真实命令交接，以及使用最终安装包中 XPC 服务的隔离测试程序验证。系统授权弹窗、实际注销重登后的登录自启、所有主题的视觉效果未进行人工界面验收；这些项目不能据此宣称完整端到端通过。未安装的编辑器只能验证启动规划和错误反馈。

## 最终验证与交付

- `scripts/ci-swift-check.sh debug`：Core 81 项、App 15 项，零失败。
- `RIGHTCLICKPRO_VERSION=0.2.0 RIGHTCLICKPRO_BUILD_NUMBER=19 scripts/package-macos.sh debug`：通过，包含嵌套 XPC、Finder 扩展、动态库的签名与部署目标检查。
- `codesign --verify --deep --strict '/Applications/RightClick Pro.app'`：通过。
- `pluginkit` 确认安装目录中的 Finder 扩展启用，主程序及扩展进程正在运行。
- 连续命令后应用窗口数为 0；最终验证期间没有出现新的 RightClick Pro 崩溃报告。
- `git diff --check`：通过。
- 用户 `config.json`、`bookmarks.json`、`cut-clipboard.json` 与测试前逐字节一致；测试前的系统剪贴板内容已恢复。

完整证据与实测脚本位于 `/Users/lee/ai/rightclick-pro/e2e/20261108-regression/`：`verification-summary.json`、`swift-check.log`、`package.log`、`command-smoke-results.json`、`xpc-smoke-results.json`、`copy-cold-crash.json`、`copy-warm-baseline.json`、`interpolation-before.log`。已完成的测试命令快照归档到该目录；操作历史中保留测试记录，便于追溯。

旧安装包备份：`/Users/lee/ai/rightclick-pro/backup/RightClickPro-0.2.0-b17-before-copy-fix-20261108.app.zip`。

源码修改位于 `Sources/RightClickProAppPreview/CommandRunWindow.swift`、`SettingsViewModel.swift`、`Sources/RightClickProCore/CommandTemplates.swift`；新增回归测试保存在 `Tests/`。修改尚未提交到 Git，仓库中原有的 mini-trellis 迁移变更未被覆盖。
