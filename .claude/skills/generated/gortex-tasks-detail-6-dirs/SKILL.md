---
name: gortex-tasks-detail-6-dirs
description: "Work in the Tasks/Detail +6 dirs area — 381 symbols across 5 files (83% cohesion)"
---

# Tasks/Detail +6 dirs

381 symbols | 5 files | 83% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/Subtask.swift`
- `Sources/Core/Networking/APIClient+Subtasks.swift`
- `Sources/DesignSystem/Components/TFAgentStateTag.swift`
- `Sources/DesignSystem/Components/TFCheckbox.swift`
- `Sources/Features/Knowledge/NoteBlockTextView.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/Subtask.swift` | taskId, done, ApiSubtask, title, titleDocument, ... |
| `Sources/Core/Networking/APIClient+Subtasks.swift` | subtasks, cachedSubtasks |
| `Sources/DesignSystem/Components/TFAgentStateTag.swift` | TFAgentStateTag, text, color |
| `Sources/DesignSystem/Components/TFCheckbox.swift` | TFSubtaskStatusRing.<init>, body, TFSubtaskState, TFSubtaskStatusRing, label, ... |
| `Sources/Features/Knowledge/NoteBlockTextView.swift` | blockID, activeMarks, controller, showLinkPrompt, NoteEditorFocusState, ... |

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
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
