# Trio for Mac · Quick start

Install the app and provider tools as described in the [setup guide](README.md). Open **Trio** in your Applications folder. Choose **Codex** for the main chat, **Collaboration** for an automatic team, or **Split view** for several independent chats. The main window stays in place when you switch.

## Start here

| I want to… | In Trio |
| --- | --- |
| Pick or pin a project | **⌘K** → **Projects**. Search by folder name or path. Press Return for the first match. **⌘O** opens the folder picker. |
| Continue a Codex conversation | **⌘⇧K** opens **Codex chats**. Click a row for a preview, or **Full Codex** for the original. |
| Pick a Codex model | Click the model name near Send. The **Reasoning** submenu shows the levels available for that model. |
| Ask about a web page | **⌥⌘B** opens the browser beside Codex. Use the browser paperclip to attach a selection, link, page text or screenshot. |
| Watch the original windows | Use **Live view** in Split view or press **⌥⌘L**. Click **Work in app** for native input. |
| Choose collaboration models | Use the Codex, Gemini and DeepSeek menus above the message. |
| Use the original desktop tools | **Full Codex** or **⌥⌘1**. Once ChatGPT has focus, **⌘⇧B** opens its built-in browser. |
| Ask from another app | Press **Option + Space** to show or hide Quick Codex. |
| Recover an unsent message | **⌘⇧D** opens **Drafts**. |
| Check remaining usage | **⌘⇧U** opens provider details and reset times. |
| Check Mac permissions | **⌘,** opens **Access & permissions**. |

## Projects, chats and models

**Projects & chats** brings together folders, Codex desktop conversations, Trio chats and drafts. Select **All folders** to widen a search. Use **Load more** for older results, the pin to keep a project at the top, and the refresh arrow to check for recent changes. If no project is selected, regular chats use a dedicated Trio workspace.

**Codex chats** previews recent text from up to 14 turns. Sending from a preview starts a separate Codex branch in the same project. The original conversation stays intact. The branch starts with read-only access. A branch shares the project files, so any edits you subsequently allow affect that folder. An active chat cannot be continued from a preview. If the original has changed, reopen the preview. **Full Codex** opens the original conversation, including its desktop tools and complete history.

The model menu reads the choices offered by the installed Codex account. **Refresh models** reloads the list. A selection on a new chat becomes the preference for new chats on that surface. Quick Codex, regular Codex and Collaboration keep separate preferences. The model setting in an existing chat applies to that chat. These choices leave the desktop app’s default alone.

**Trio chats** contains conversations saved on this Mac. Right-click a recent chat to hide it. Use **Hidden** to see it again. Provider sessions can resume while the provider still has them.

## One window and split view

| Shortcut or control | Action |
| --- | --- |
| ⌘1, ⌘2, ⌘3 | Show one, two or three harness panes |
| Layout menu | Choose from nine arrangements |
| Pane name | Change harnesses or swap two that are already visible |
| Divider | Drag to resize or double-click to balance |
| Diagonal arrows and Last split | Focus a pane, then restore the split |
| ⌘N | Start a conversation in the active chat pane |
| Return or Shift + Return | Send a chat message or add a line |
| ⌘Return | Send the current request, including in Collaboration |

**Trio chat** keeps the conversation inside the main window. The installed tools run in the background. Codex and Antigravity can run project commands without an open terminal window. The **…** menu also offers **Web app** and, for Codex and Antigravity, **Terminal**. Those views have their own sessions, sign-ins, prompts and access settings. DeepSeek’s Web app runs locally.

## Direct tabs and Live view

| Surface | What you see | Where you type |
| --- | --- | --- |
| Trio chat | A chat inside the main window with streamed responses and tool status | In Trio |
| Web app or Terminal | A separate provider session inside a pane | In the pane |
| Direct | A small, floating row of tabs above one or more original Mac windows | In each original application |
| Live view | A local, read-only preview of one or more selected original windows inside Trio | Click the preview to enter Direct |

**Direct** keeps the provider's menus, tools, input methods and sign-in screens available. With Accessibility enabled, choose **Full Codex**, **Full Antigravity** or **Full DeepSeek**. Trio places the app once, withdraws the main window and follows changes using window notifications. It does not repeatedly drag a window back into place. Switching between tabs reuses an open window. When appropriate, an inactive app with only one window is hidden. Switch back using **Trio chat**. Returning from a single Direct tab also resets that sidebar shortcut to chat. The layout button opens the app arrangement editor. Choose a layout, change or swap harnesses and select **Open Direct**. Drag a divider and release to apply the change.

macOS still owns each original window. They remain separate in Mission Control and the Dock. Leave full screen first. Apps may require a wider pane or show their own dialog. A manually maximized window may leave no room for the tabs. Restore its size or bring Trio forward from the Dock. Use **Refit** for a changed split. Press **⌘⇧R** while Trio is active to release the arrangement. Trio attempts to restore the original positions and the previous hidden or minimized state.

**Live view** uses ScreenCaptureKit. Start the original apps first. Select **Live view** in the split toolbar or Direct tabs. On macOS 15.2 or later you can choose one window in Apple's picker when prompted. With general screen access, a single eligible window can start automatically after you select Live view. If several windows match, choose one explicitly. On older versions allow screen access and keep one main window available. A stopped, covered or paused pane stops receiving new frames. The preview carries no audio and writes no video. Click **Work in app** to switch into Direct, which needs Accessibility. **Stop live view** or Escape returns to Trio.

## Two ways to browse

**Browser** in Trio keeps WebKit tabs beside the Codex chat. Use **⌘T** for a tab, **⌘L** to edit the address, **⌘⇧W** to close the tab and **⌘⇧A** to attach selected text. Closing the last tab returns focus to chat. Plain search terms go to Google. The browser has its own website sign-ins. Its tabs are shared across projects during the session.

The browser paperclip adds material to your unsent Codex draft. **Screenshot of this tab** captures the visible part of that page. Link references omit the query and fragment. A URL path, page text or picture can still contain private information. Check the attachment and destination folder before sending.

**ChatGPT browser** focuses the original ChatGPT desktop app through Full Codex. Press **⌘⇧B** while ChatGPT is active. This is where the original browser tools live. **ChatGPT on the web** in Trio opens the website and may ask you to sign in separately. See [OpenAI’s desktop browser guide](https://help.openai.com/en/articles/20001277-using-the-built-in-browser-in-the-chatgpt-desktop-app) and [desktop commands](https://learn.chatgpt.com/docs/app/commands).

## Quick Codex, Appshots and files

Press **⌥Space** or click the overlapping windows in the menu bar to toggle the floating panel. **Escape** hides it and preserves your draft. If macOS reserves the shortcut, the panel shows **Menu bar**. Quick starts read-only with a separate history. Its **…** menu lets you use the current project, choose another, allow edits or reopen previous quick chats.

Drop files into a chat, press **⌘⇧O**, paste a copied file or image with **⌘V**, or use the paperclip. Use the window or viewfinder button for one Appshot. Click an attachment to preview it and × to remove it. Up to 12 items fit in one message. Use Codex, Quick Codex or Collaboration for pictures. Other file references include local paths and available excerpts. A folder reference can allow the provider to inspect relevant files.

### Mac permissions

For a single window, try **⌥Space → Appshot** first. Point at the window in Apple’s picker, choose **Share This Window** if prompted, then check that the picture appears in your draft. Press **⌥Space** again to cancel a pending Quick capture. [Apple’s picker can grant access just to the selected window](https://developer.apple.com/videos/play/wwdc2023/10053/?time=376), even when Trio’s general screen access is off. Sending is a separate step.

Open **⌘,** in Trio for **Access & permissions**.

- **Fit original windows** — Choose **Set up**. On this Mac, use **Privacy & Security → System & App Protection Override**. Older systems may call it **Accessibility**. If offered **Choose Apps**, select only **ChatGPT**, **Antigravity** and **DeepSeek Harness**. Choose **At Any Time** for those apps if you want uninterrupted switching, or **Ask First** for a prompt. [Apple explains the access options](https://support.apple.com/en-us/149699).
- **Capture screen areas and preview windows** — Choose **Request screen access** and enable Trio in **Screen & System Audio Recording**. This allows access to other visible content. Trio starts a single Appshot or local Live view only when you request it.
- **Check the result** — Use Touch ID or enter your password directly on the Mac if asked. Restart Trio if prompted, then open **⌘, → Check again**. Look for **Accessibility on** and **Screen access on**. Test **Full Antigravity** and look for the **Direct** tab strip. Use **⌘⇧R** in Trio to restore the windows.

If System Settings shows access and Trio still reports it off after restarting, the Mac may have kept a permission entry for an older local build. In the affected list, select only **Trio.app** and click **−**. This removes a permission entry and leaves the app, projects and chats intact. Click **+**, press **⌘⇧G**, type **~/Applications/Trio.app**, press Return and choose **Add**. Check the settings above for that entry. Leave all other apps in the list alone.

Regular chat, file attachments, the side browser and tab snapshots work with both permissions off. To copy a window manually, press **⌃⇧⌘4**, tap **Space**, click the window, then paste into Trio with **⌘V**. See [Apple’s screenshot shortcuts](https://support.apple.com/en-us/102646) and [screen recording controls](https://support.apple.com/guide/mac-help/mchld6aa7d23/mac).

## Collaboration

Choose a trusted project, describe your goal and select **Run team**. Hover over a mode for about a second to read its explanation.

| Mode | Work assigned | Maximum provider calls |
| --- | --- | --- |
| Efficiency | Antigravity plans and checks. Codex builds and tests. | 3 |
| Auto | Antigravity assesses difficulty while planning. Trio shows the selected workflow, model, reasoning level and reason. | 5, 9 or 13 depending on your ceiling |
| Balanced | Codex and Antigravity plan separately and both review the implementation. | 5 |
| Serious | Adds a filename inventory and up to one repair followed by two new checks. | 9 |
| All Out | Adds another design check and up to two repairs with both reviewers. | 13 |

### Pick a model for each role

- **Codex** lets you use the account default, choose a particular model and select a supported reasoning level. With Auto, choose **Match model to task** for adaptive selection.
- **Gemini** lists single-model choices returned by Antigravity. Choose **Antigravity default** to let the provider use its usual model. Refresh if the list is stale. The selection is used for design, difficulty assessment and review.
- **DeepSeek** offers **Flash** and **V4 Pro** for sorting filenames. Flash is the recommended default. Choosing Pro can cost more and leaves the role unchanged. **Idle** means the selected mode will not request a list. Auto can skip it after assessing difficulty.
- Main chat, Collaboration and Quick Codex retain separate model preferences. A new chat can set a default for that surface. A loaded Trio chat keeps its own selections. Changing a model in Trio leaves the original app's preferences alone.

For everyday use, leave **Auto** on **Match model to task**. A simple job can take the three-call Efficiency path. More complex work gets additional planning, checks or repairs. The default ceiling is **Serious**. Choose **Balanced** to cap Auto at five calls, or explicitly allow **All Out**. Pin a model to override automatic model selection. A provider call may involve several model requests and can use paid credits. The cost per call varies.

Codex is the only project writer on the team. Only Codex receives raw attachments, though the other reviewers can see its reports. Mention what matters in any screenshot in the request so the planner can account for it. In Serious and All Out, DeepSeek may sort a limited sample of eligible filenames in an empty working folder. Its response stays out of planning, code, repairs and quality decisions. Empty projects skip this step.

## Access, usage and recovery

- The **Auto** control in an individual chat governs project access. Codex offers **Read only** and Antigravity offers **Plan**. DeepSeek chat is read-only. Expand actions to see tool activity. Review any request for **Allow once** before approving it.
- In Trio, edit-enabled chats and team jobs wait for earlier editors in overlapping folders. Separate projects and read-only chats can run in parallel. Terminal sessions, web apps and other programs manage their own access.
- Type your next message while a reply streams. It waits for you to send it. Scroll up to pause following the reply, then click **Latest** to return. Stop interrupts a turn and keeps completed file changes. **Restore draft** can recover a failed or stopped request.
- **Drafts** saves unsent text and routing details on this Mac by default. Pause this in **⌘⇧D**. Draft attachments stay in memory and need reattaching after a restart. Trio stores local transcripts with attachment names, session references and action summaries. Providers maintain their own records. Keep secrets out of prompts, files and shared projects.
- **⌘W** closes the main window while jobs continue. Right-click the menu bar icon to find active chats. An exclamation mark indicates pending input. **⌘0** shows Trio when it is active. **⌘Q** quits and stops local work.
- **Usage left** shows reported percentages and reset times in local time. Mint marks Codex, violet marks Gemini, orange marks the Claude and GPT group, and blue marks DeepSeek. Providers refresh independently. **Cached** means the last successful check is being shown. DeepSeek’s connector reports no remaining percentage. Look in **DeepSeek → … → Web app** for account details. **Google AI Pro** links to Google tools, including AI Studio, and their separate usage pages. Availability and charges depend on the account and product.

Provider references include [Codex app server](https://learn.chatgpt.com/docs/app-server), [Antigravity headless mode](https://antigravity.google/docs/cli/headless/), [Antigravity access modes](https://antigravity.google/docs/cli/modes/), [DeepSeek headless sessions](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/bundle/headless/README.md), [DeepSeek Web](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/bundle/web-app/README.md) and [Google AI Pro benefits](https://support.google.com/googleone/answer/14534406).
