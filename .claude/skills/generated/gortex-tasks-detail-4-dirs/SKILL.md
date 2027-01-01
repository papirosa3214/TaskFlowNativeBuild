---
name: gortex-tasks-detail-4-dirs
description: "Work in the Tasks/Detail +4 dirs area — 284 symbols across 3 files (88% cohesion)"
---

# Tasks/Detail +4 dirs

284 symbols | 3 files | 88% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/CollaborationPlan.swift`
- `Sources/Core/Networking/APIClient+CollaborationPlan.swift`
- `Tests/CollaborationPlanLiveTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/CollaborationPlan.swift` | instructions, authority, fromSlot, actorName, tabNumbers, ... |
| `Sources/Core/Networking/APIClient+CollaborationPlan.swift` | plan, CollaborationPlanEnvelope, applyCollaborationPlanOps, suggested, FanoutSuggestionEnvelope, ... |
| `Tests/CollaborationPlanLiveTests.swift` | testOpEncodesOnlyFilledFields, object, plan, text, op, ... |

## Connected Communities

- **Core/Networking +11 dirs** (2 cross-edges)
- **Core/Models +3 dirs · AgentTraceView** (1 cross-edges)
- **DesignSystem/Components +4 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-451")
explore(operation:"context", task:"understand Tasks/Detail +4 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
