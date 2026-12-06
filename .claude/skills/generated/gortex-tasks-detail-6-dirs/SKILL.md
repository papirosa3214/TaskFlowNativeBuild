---
name: gortex-tasks-detail-6-dirs
description: "Work in the Tasks/Detail +6 dirs area — 381 symbols across 14 files (83% cohesion)"
---

# Tasks/Detail +6 dirs

381 symbols | 14 files | 83% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/Subtask.swift`
- `Sources/Core/Networking/APIClient+Subtasks.swift`
- `Sources/DesignSystem/Components/TFAgentStateTag.swift`
- `Sources/DesignSystem/Components/TFCheckbox.swift`
- `Sources/Features/Knowledge/NoteBlockTextView.swift`
- `Sources/Features/Tasks/Detail/CollaborationPlanView.swift`
- `Sources/Features/Tasks/Detail/SubtaskWorkPlanView.swift`
- `Sources/Features/Tasks/Detail/TaskActivityFeed.swift`
- `Sources/Features/Tasks/Detail/TaskJournalView.swift`
- `Sources/Features/Tasks/Support/TaskDateText.swift`
- `Sources/Features/Tasks/Support/TaskToast.swift`
- `Sources/Features/Tasks/TaskCardContent.swift`
- `Sources/Features/Tasks/TaskFormScreen.swift`
- `Sources/Features/Tasks/TaskFormViewModel.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/Subtask.swift` | taskId, done, ApiSubtask, title, titleDocument, ... |
| `Sources/Core/Networking/APIClient+Subtasks.swift` | subtasks, cachedSubtasks |
| `Sources/DesignSystem/Components/TFAgentStateTag.swift` | TFAgentStateTag, text, color |
| `Sources/DesignSystem/Components/TFCheckbox.swift` | TFSubtaskStatusRing.<init>, body, TFSubtaskState, TFSubtaskStatusRing, label, ... |
| `Sources/Features/Knowledge/NoteBlockTextView.swift` | blockID, activeMarks, controller, showLinkPrompt, NoteEditorFocusState, ... |
| `Sources/Features/Tasks/Detail/CollaborationPlanView.swift` | subtasks |
| `Sources/Features/Tasks/Detail/SubtaskWorkPlanView.swift` | subtaskID, realtime, response, body, loaded, ... |
| `Sources/Features/Tasks/Detail/TaskActivityFeed.swift` | commentContent, row |
| `Sources/Features/Tasks/Detail/TaskJournalView.swift` | acceptReview, returnToWorkFromReview, AgentOwnerActionKind, commentRequired, returnToWorkFromInProgress, ... |
| `Sources/Features/Tasks/Support/TaskDateText.swift` | n10, month, hm, totalEnd, n100, ... |
| `Sources/Features/Tasks/Support/TaskToast.swift` | message, TaskToastMessage.<init>, taskToast, text, TaskToastModifier, ... |
| `Sources/Features/Tasks/TaskCardContent.swift` | AutosaveFieldsModifierTail, completedText, preview, approveCollaborationPlan, activity, ... |
| `Sources/Features/Tasks/TaskFormScreen.swift` | arm, body, enabled, identifier, text, ... |
| `Sources/Features/Tasks/TaskFormViewModel.swift` | reorderSubtasks, toggleSubtaskDone, renameSubtask, loadReports, acceptSubtask, ... |

## Entry Points

- `Sources/Features/Tasks/TaskCardContent.swift::TaskCardContent.nativeSubtaskRow`

## Connected Communities

- **Tests +11 dirs** (7 cross-edges)
- **Core/Networking · cached** (1 cross-edges)
- **Tasks/Detail +4 dirs** (1 cross-edges)
- **Core/Networking +11 dirs** (1 cross-edges)
- **Core +3 dirs · LiveActivityService** (1 cross-edges)
- **Features/Tasks +1 dirs · TaskFamilyEdgeTabs** (1 cross-edges)
- **Tasks/Detail · TaskJournalView** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-443")
explore(operation:"context", task:"understand Tasks/Detail +6 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Sources/Features/Tasks/TaskCardContent.swift::TaskCardContent.nativeSubtaskRow"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
