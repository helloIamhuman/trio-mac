![Trio for Mac](docs/Trio-for-Mac.jpg)

# Trio for Mac

[English](README.md) · [下载最新版](https://github.com/helloIamhuman/trio-mac/releases/latest) · [快捷键与使用指南](Quick-start.md) · [隐私说明](docs/Privacy.md) · [版本记录](CHANGELOG.md)

Trio 把 **Codex、Antigravity 和 DeepSeek Harness** 放到同一个 Mac 工作台。你可以分别聊天、自由分屏，也可以让它们围绕同一个项目做规划、实现和复核。

![Trio 协作界面，使用演示项目和示例额度](docs/Collaboration.jpg)

*截图里的项目和额度仅用于演示。实际可选模型、额度和费用取决于你的账号。*

## 开始使用

1. 安装 macOS 14 或更新版本、Python 3，以及要使用的 AI 工具。先在各自的官方应用中登录。Codex 需要 ChatGPT 桌面版附带的命令行工具或 `codex`，Antigravity 使用 `agy`，DeepSeek Harness 使用 `dsh`。完整原版功能还需要对应的桌面应用。
2. 在 [Releases](https://github.com/helloIamhuman/trio-mac/releases/latest) 下载 **Trio.zip**，核对 **SHA256SUMS.txt**，解压后移入“应用程序”。通用安装包包含 Apple 芯片和 Intel 两种架构。当前版本使用本地签名，尚未通过 Apple 公证。若系统阻止打开，建议检查源码后在本机编译，保留系统安全设置。
3. 按 **⌘K** 选择项目。第一次可以用项目副本试运行。选 **Collaboration**，输入目标和验收标准，再点 **Run team**。每次发布前请核对改动和测试结果。

## 协作怎么分工

在输入框上方选择 Codex 模型和推理强度、Gemini 模型，以及 DeepSeek 的整理模型。鼠标停在模式上约一秒就能查看说明。

| 模式 | 分工 | 命令行调用上限 |
| --- | --- | ---: |
| Efficiency | Gemini 做规划和验收，Codex 实现并测试 | 3 |
| Auto | Gemini 判断难度，Trio 按设定上限选择流程，也可自动匹配 Codex 模型 | 5、9 或 13 |
| Balanced | 两边分别规划，完成后独立复核 | 5 |
| Serious | 增加文件名整理，最多修正一次并双重复查 | 9 |
| All Out | 动手前再审一轮方案，最多修正两次，每次重新复查 | 13 |

团队内只有 Codex 修改项目。DeepSeek 在临时空目录中整理一小批文件名，不参与方案、实现或质量判断。默认用 Flash，也可以换成 V4 Pro。一次命令行调用可能包含多次模型请求，调用上限无法保证费用上限。请使用可信目录，留意文件名本身可能包含的信息。

## 一个工作台，多种用法

- **Trio chat** 在同一窗口聊天，后台工具可处理命令。**Split view** 提供九种布局，可换位、拖动调宽，双击分隔线恢复均分。
- **Direct** 收起 Trio 主窗口，用轻量标签栏切换原版应用，保留原生菜单、输入和 ChatGPT 浏览器。macOS 仍单独管理这些窗口。**Live view** 在 Trio 内只读预览原窗口，点击可进入 Direct。预览不录音、不保存视频。
- **⌘⇧K** 预览 Codex 历史对话，发送时会创建分支。分支和原聊天共用项目文件。**⌘⇧D** 找回文字草稿。**⌘W** 关闭主窗口，任务继续。退出应用会中止本地任务。
- **⌥ 空格** 呼出或隐藏悬浮 Codex，支持拖文件、粘贴图片、单窗截图和区域截图。发送前可以检查或移除附件。
- **⌥⌘B** 打开侧边浏览器，可把选中文本、链接、网页摘要或截图放进草稿。要用 ChatGPT 原版浏览器，请进入 Full Codex 后按 **⌘⇧B**。
- **⌘⇧U** 查看服务商返回的剩余额度和重置时间。DeepSeek 未提供百分比时请看它的账户页。**Google AI Pro** 目录提供 AI Studio、NotebookLM、Flow、Workspace 等入口，具体权益由各服务决定。
- **⌘,** 查看权限。普通聊天和文件附件可在两项权限都关闭的情况下使用。Direct 需要辅助功能。截图和实时预览使用屏幕捕获，支持的系统可以单独选择窗口。

## 从源码构建

在项目根目录运行以下命令。需要近期的 Xcode 或命令行工具、macOS SDK 和 Python 3。离线测试无需调用付费模型。

```sh
zsh work/test.sh
RELEASE=1 zsh work/build.sh
codesign --verify --deep --strict "$(cat work/build-path)"
```

安装包位于 `outputs/Trio.zip`。Trio 是第三方独立项目，使用你已有的账号。安装包不含账号、密钥、模型权重或额度。内含 SwiftTerm 的源码及其 [MIT 许可](work/Dependencies/SwiftTerm/LICENSE)。
