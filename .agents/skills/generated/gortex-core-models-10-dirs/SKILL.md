---
name: gortex-core-models-10-dirs
description: "Work in the Core/Models +10 dirs area — 400 symbols across 25 files (83% cohesion)"
---

# Core/Models +10 dirs

400 symbols | 25 files | 83% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/AttentionFeed.swift`
- `Sources/Core/Models/ChatModelCatalog.swift`
- `Sources/Core/Models/Label.swift`
- `Sources/Core/Models/RoleChat.swift`
- `Sources/Core/Models/Task.swift`
- `Sources/Core/Models/TaskVisibility.swift`
- `Sources/Core/Models/TaskWorkCards.swift`
- `Sources/Core/Networking/APIClient+Directory.swift`
- `Sources/Core/Networking/APIClient+Projects.swift`
- `Sources/Core/Networking/APIClient+Tasks.swift`
- `Sources/Core/Store/LocalStore.swift`
- `Sources/Core/Stores/TaskStore.swift`
- `Sources/DesignSystem/Components/TaskPlanCardRow.swift`
- `Sources/Features/Planner/PlannerRangeDate.swift`
- `Sources/Features/Projects/ProjectCard.swift`
- `Sources/Features/Projects/ProjectTaskFilter.swift`
- `Sources/Features/Projects/ProjectTasksScreen.swift`
- `Sources/Features/Secretary/SecretaryDraftCard.swift`
- `Sources/Features/Tasks/ClosedTaskSheet.swift`
- `Sources/Features/Tasks/TaskCardContent.swift`
- `Sources/Features/Tasks/TaskFormScreen.swift`
- `Tests/SystemSummaryClosedIncidentTests.swift`
- `Tests/TaskVisibilityTests.swift`
- `Tests/TaskWorkCardsTests.swift`
- `Tests/Today/TestTaskFactory.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/AttentionFeed.swift` | previewLine |
| `Sources/Core/Models/ChatModelCatalog.swift` | isFree |
| `Sources/Core/Models/Label.swift` | ApiLabel, color, ownerId, id, name |
| `Sources/Core/Models/RoleChat.swift` | ApiTaskChat, title, displayTitle, membersCount, id, ... |
| `Sources/Core/Models/Task.swift` | rowAvatarPortrait, createdAtDate, status, id, ApiTaskAncestor, ... |
| `Sources/Core/Models/TaskVisibility.swift` | liveTasks, outcomeLabel, isClosed, isLive, TaskVisibility |
| `Sources/Core/Models/TaskWorkCards.swift` | work, TaskWorkCards, ordinary, isWorkCard, split |
| `Sources/Core/Networking/APIClient+Directory.swift` | tasks, labels, projects, DirectorySearchResult |
| `Sources/Core/Networking/APIClient+Projects.swift` | labels |
| `Sources/Core/Networking/APIClient+Tasks.swift` | tasks, response, task, full, TaskBatchEnvelope, ... |
| `Sources/Core/Store/LocalStore.swift` | tasks |
| `Sources/Core/Stores/TaskStore.swift` | mergeBase, payload, snapshot, apply, restored, ... |
| `Sources/DesignSystem/Components/TaskPlanCardRow.swift` | TaskPlanCardData, doneCount, totalCount, planStatus, isApproved, ... |
| `Sources/Features/Planner/PlannerRangeDate.swift` | groupByDate |
| `Sources/Features/Projects/ProjectCard.swift` | overdue, progress, docWord, mod100, metrics, ... |
| `Sources/Features/Projects/ProjectTaskFilter.swift` | matches |
| `Sources/Features/Projects/ProjectTasksScreen.swift` | workCardTasks, pendingDetail, treeRow, showFiles, deleteTask, ... |
| `Sources/Features/Secretary/SecretaryDraftCard.swift` | api, isOwner, executable, mod10, errorText, ... |
| `Sources/Features/Tasks/ClosedTaskSheet.swift` | ClosedTaskSheet, archiveDate, title, dismiss, onDelete, ... |
| `Sources/Features/Tasks/TaskCardContent.swift` | searchText, dismiss, candidates, tasks, excludedIDs, ... |
| `Sources/Features/Tasks/TaskFormScreen.swift` | allChildren |
| `Tests/SystemSummaryClosedIncidentTests.swift` | test_archivedTaskBumpsRevision |
| `Tests/TaskVisibilityTests.swift` | task, testClosedTaskIsNotLive, testLiveTasksDropClosed, data, closed, ... |
| `Tests/TaskWorkCardsTests.swift` | split, items, testNoKeyOrBlankKeyIsOrdinary, testTaskWithIncidentKeyIsWorkCard, TaskWorkCardsTests, ... |
| `Tests/Today/TestTaskFactory.swift` | makeTask, make |

## Entry Points

- `Sources/Core/Models/Task.swift::ApiTask.<init>`

## Connected Communities

- **Core/Networking +11 dirs** (2 cross-edges)
- **Core/Models +4 dirs · RoleChatMessage** (1 cross-edges)
- **Tests · data** (1 cross-edges)
- **Tests +14 dirs** (1 cross-edges)
- **Tests +1 dirs · apply** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-365")
explore(operation:"context", task:"understand Core/Models +10 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Sources/Core/Models/Task.swift::ApiTask.<init>"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
