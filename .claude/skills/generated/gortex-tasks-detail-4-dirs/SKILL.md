---
name: gortex-tasks-detail-4-dirs
description: "Work in the Tasks/Detail +4 dirs area — 284 symbols across 8 files (88% cohesion)"
---

# Tasks/Detail +4 dirs

284 symbols | 8 files | 88% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/CollaborationPlan.swift`
- `Sources/Core/Networking/APIClient+CollaborationPlan.swift`
- `Sources/Features/Coordination/CoordinationStageSheet.swift`
- `Sources/Features/Tasks/Detail/CollaborationPlanView.swift`
- `Sources/Features/Tasks/Detail/PlanReworkCollapse.swift`
- `Sources/Features/Tasks/Detail/PlanStepSheets.swift`
- `Sources/Features/Tasks/Detail/PlanWorkSelectionView.swift`
- `Tests/CollaborationPlanLiveTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/CollaborationPlan.swift` | instructions, authority, fromSlot, actorName, tabNumbers, ... |
| `Sources/Core/Networking/APIClient+CollaborationPlan.swift` | plan, CollaborationPlanEnvelope, applyCollaborationPlanOps, suggested, FanoutSuggestionEnvelope, ... |
| `Sources/Features/Coordination/CoordinationStageSheet.swift` | skip, remove, run |
| `Sources/Features/Tasks/Detail/CollaborationPlanView.swift` | updated, content, pendingApprovalPlanId, limitExhausted, level, ... |
| `Sources/Features/Tasks/Detail/PlanReworkCollapse.swift` | Result, collapse, from, root, slots, ... |
| `Sources/Features/Tasks/Detail/PlanStepSheets.swift` | body, otherNodes, orderedAfter, stepLabel, expectedResult, ... |
| `Sources/Features/Tasks/Detail/PlanWorkSelectionView.swift` | choice, stateText, body, onUpdated, subtasks, ... |
| `Tests/CollaborationPlanLiveTests.swift` | testOpEncodesOnlyFilledFields, object, plan, text, op, ... |

## Entry Points

- `Sources/Features/Tasks/Detail/CollaborationPlanView.swift::CollaborationPlanGraph.node`

## Connected Communities

- **Core/Networking +11 dirs** (2 cross-edges)
- **Core/Models +3 dirs · AgentTraceView** (1 cross-edges)
- **DesignSystem/Components +4 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-451")
explore(operation:"context", task:"understand Tasks/Detail +4 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Sources/Features/Tasks/Detail/CollaborationPlanView.swift::CollaborationPlanGraph.node"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
