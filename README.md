![Trio for Mac · Three AI tools, one workspace](docs/Trio-for-Mac.jpg)

# Trio for Mac

[简体中文](README.zh-CN.md) · [Download](https://github.com/helloIamhuman/trio-mac/releases/latest) · [Quick start](Quick-start.md) · [Privacy](docs/Privacy.md) · [Architecture](docs/Architecture.md) · [Release notes](CHANGELOG.md)

Trio brings **Codex, Antigravity and DeepSeek Harness** into a macOS workspace. Open a project, work in separate chats or let a team plan a change, implement it and review the result. Trio connects to provider tools already installed on your Mac.

![Collaboration with an example project, model menus and illustrative usage meters](docs/Collaboration.jpg)

*Illustrative project and usage data. Model names, quotas and access depend on your accounts.*

## Try a first task

1. Press **⌘K** to choose a project. Start in a disposable copy if you want to try editing.
2. Open **Collaboration**, choose **Auto** and set the maximum workflow. The model menus above the message let you pin the Codex model and reasoning level, the Gemini model, and DeepSeek's inventory model.
3. Ask for a small change with a clear test. For example, “Add a keyboard shortcut to pause this timer. Test pause, resume and reset.” Check the plan, review results and file changes before you ship.

## Choose the right surface

| If you want to… | Use |
| --- | --- |
| Keep the conversation in one window | **Trio chat**. Background tools can run project commands without an open terminal. |
| Compare several answers | **Split view**. Pick one of nine layouts, swap providers and drag the dividers. |
| Use a provider's original menus and tools | **Direct**. Trio withdraws its large window and places a tab strip beside the original Mac windows. macOS keeps these windows separate. |
| Watch several original windows | **Live view**. A silent, read-only preview runs inside Trio. Click a preview to work in Direct. |
| Ask from anywhere | **⌥Space** toggles Quick Codex. Drop a file, paste an image or choose a window for an Appshot. |
| Continue earlier work | Open a Codex chat with **⌘⇧K**, preview it and branch it. **⌘⇧D** recovers local text drafts. |
| Bring in web context | **⌥⌘B** shows Trio’s browser. Attach selected text, a link, a page excerpt or a tab snapshot. Full Codex keeps the original ChatGPT browser available. |
| Check limits | **⌘⇧U** shows reported balances and reset times. DeepSeek's connector reports no percentage. |
| Find more tools | The Google AI Pro directory links to AI Studio, NotebookLM, Flow, Workspace and other products. Separate sign-ins and charges may apply. |

## How Collaboration works

| Mode | Who does what | Maximum CLI calls |
| --- | --- | ---: |
| Efficiency | Gemini plans and checks. Codex implements and tests. | 3 |
| Auto | Gemini assesses difficulty. Trio selects a workflow up to the chosen ceiling, with optional Codex model matching. | 5, 9 or 13 |
| Balanced | Gemini and Codex plan separately and both review the implementation. | 5 |
| Serious | Adds a filename inventory and one possible repair with two new reviews. | 9 |
| All Out | Adds a design review before implementation and up to two repairs with fresh reviews. | 13 |

Only Codex writes project files in Collaboration. DeepSeek receives a limited sample of eligible filenames in a temporary directory. Its output stays out of the technical plan, implementation, fixes and review decisions. A single CLI call can involve multiple model requests. **Call limits are not spending limits.**

## Install

Use macOS 14 or later. The release contains Apple Silicon and Intel executables. Install Python 3 and the provider tools you intend to use. Sign in through the providers' own apps. Trio includes no AI accounts, credits or model weights.

- **Codex** uses the Codex CLI bundled with ChatGPT for Mac or an installed `codex` executable.
- **Antigravity** uses `agy` for Gemini. **DeepSeek Harness** uses the Mac app's `dsh` CLI or an installed executable.
- Trio checks the standard Applications folders, then supported CLI locations including `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. For Direct and Live view, install the corresponding desktop app as well.

Download **Trio.zip** and **SHA256SUMS.txt** from the [latest release](https://github.com/helloIamhuman/trio-mac/releases/latest). Verify the archive against the listed SHA-256 value, extract it and move Trio into Applications. The build is ad-hoc signed and has no Apple notarization. If Gatekeeper blocks it, review and build the source locally. Keep macOS protections enabled.

**⌘,** shows the optional macOS permissions. Regular chats and file attachments work with both off. Direct needs Accessibility. Live view and Appshots use screen capture, with a per-window picker where supported. [See what leaves the Mac](docs/Privacy.md).

## Build and test

Use Xcode or its command line tools with a recent macOS SDK and Python 3. The offline suite uses simulated providers and sample data. No live model calls are needed.

```sh
zsh work/test.sh
RELEASE=1 zsh work/build.sh
codesign --verify --deep --strict "$(cat work/build-path)"
```

The build writes `outputs/Trio.zip`. Use `TRIO_UNIVERSAL=1 RELEASE=1 zsh work/build.sh` to build both architectures with a compatible SDK. The compiler cache stays outside the checkout. The [implementation notes](docs/Architecture.md) list data paths, integration details and test coverage.

Trio is an independent project. Product names belong to their respective owners. The included [SwiftTerm source](work/Dependencies/SwiftTerm) retains its [MIT license](work/Dependencies/SwiftTerm/LICENSE).
