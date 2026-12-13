# Privacy and access

Trio runs locally and connects to the AI tools you install. Your provider accounts, their own tools, sign-in rules, retention policies, charges and network connections still apply. Treat prompts, project paths, filenames and screenshots as information that can leave your Mac.

## When you send a message

- Direct chats use the chosen provider. Edit access can allow commands and project modifications. Review approval requests. Web apps and terminal sessions have independent settings.
- A collaboration run shares the task, recent context, plans and implementation reports with the planning and reviewing providers. Only Codex receives the team’s raw attachments. Reviews can still contain descriptions or excerpts from those attachments.
- In Serious and All Out, DeepSeek can receive a limited set of relative filenames. It runs in a temporary directory with read-only access. Trio accepts only identifiers of listed names and keeps them out of the technical handoff. Filename filtering is best effort. Keep sensitive material outside selected projects.
- Tab text, selected text, links and screenshots enter the draft only through explicit attachment actions. Inspect them before sending. A linked local folder can allow the provider to inspect its contents. Treat websites and project files as untrusted inputs.

## On your Mac

Trio keeps conversations, provider session identifiers, file names, usage snapshots and unsent text under `~/Library/Application Support/Trio`. Its text-draft journal excludes attachment bytes and page excerpts. Reattach files after a restart. You can pause text-draft saving in **Projects & chats → Drafts**. Local preferences include project and model choices. Provider history is managed separately.

The side browser has its own website data. The optional DeepSeek web surface starts a local, loopback-only service. Leaving a chat or closing the window can leave sessions active. Quit Trio to stop its local workers.

## System permissions

Regular chats can run without Accessibility or Screen Recording. Direct uses Accessibility to arrange and follow original windows. That OS permission is capable of controlling other apps. Restrict access to the provider apps where macOS offers that option. Live view shows selected windows without audio or saved video. Appshots capture an image on request. A general screen recording grant can cover other visible content, so prefer a window picker when possible. You can revoke either permission in System Settings.

## Reporting an issue

Reproduce the problem in a sample project. Remove prompts, private paths, credentials, screenshots of real work, account data and hidden session identifiers from public bug reports.
