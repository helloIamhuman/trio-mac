# Release notes

## 2.4.0 · Trio for Mac

- **Direct tabs** keep a small control strip over the original desktop applications. Window notifications replace the old alignment timer. Switching reuses existing windows and avoids per-switch minimization. Drag a divider to preview a new split, then release to apply it.
- **Live view** brings selected windows into Trio as silent, read-only previews. Click a preview to take control in the original app. Offscreen panes pause capture.
- **Collaboration models** let you select Gemini and DeepSeek alongside the Codex model and reasoning level. DeepSeek can only sort filenames in eligible workflows. Earlier histories load with conservative defaults.
- **Project continuity** includes local text drafts, chat previews, new branches, overlapping edit protection and in-window file, web and image attachments.
- **Distribution** includes a universal Mac build, a self-contained source archive and offline checks. See the [quick start](Quick-start.md) for setup and shortcuts.

### Known limits

Direct uses macOS window management. The original apps remain separate processes and windows. Native full screen and small displays can constrain layouts. Live view is view-only. Some providers omit quota details or restrict individual models. Permissions can require renewal after an update. The release uses an ad-hoc signature and is not Apple-notarized.
