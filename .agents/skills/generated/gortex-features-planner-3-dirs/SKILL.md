---
name: gortex-features-planner-3-dirs
description: "Work in the Features/Planner +3 dirs area — 196 symbols across 10 files (92% cohesion)"
---

# Features/Planner +3 dirs

196 symbols | 10 files | 92% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/DesignSystem/Components/TFNativeHeader.swift`
- `Sources/Features/Planner/PlannerDaySheet.swift`
- `Sources/Features/Planner/PlannerMonthView.swift`
- `Sources/Features/Planner/PlannerRangeDate.swift`
- `Sources/Features/Planner/PlannerScreen.swift`
- `Sources/Features/Planner/PlannerWeekView.swift`
- `Sources/Features/Routines/RoutinePlanner.swift`
- `Sources/Features/Routines/RoutinePlannerView.swift`
- `Sources/Features/Routines/RoutineScheduleProjection.swift`
- `Tests/CalendarDateMathTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/DesignSystem/Components/TFNativeHeader.swift` | systemName, tint, body, TFPlannerToolbarIcon, weight |
| `Sources/Features/Planner/PlannerDaySheet.swift` | date, occurrences, body, content, UpcomingDaySheetContent, ... |
| `Sources/Features/Planner/PlannerMonthView.swift` | initialMonth, weekdayHeader, start, reduce, cal, ... |
| `Sources/Features/Planner/PlannerRangeDate.swift` | weekdaysShort, formatDayColumnLabel, monthsGen, eh, startStr, ... |
| `Sources/Features/Planner/PlannerScreen.swift` | routineOccurrences, UpcomingScreen, ViewMode, projectStore, loadedRoutineRevision, ... |
| `Sources/Features/Planner/PlannerWeekView.swift` | inWeek, onPickDate, UpcomingWeekView.<init>, onPrevWeek, monday, ... |
| `Sources/Features/Routines/RoutinePlanner.swift` | Response, load, response, occurrences, occurrences, ... |
| `Sources/Features/Routines/RoutinePlannerView.swift` | onOpen, RoutineOccurrenceRow, body, body, schedule, ... |
| `Sources/Features/Routines/RoutineScheduleProjection.swift` | RoutineOccurrence, taskId, status, projectId, visible, ... |
| `Tests/CalendarDateMathTests.swift` | testПодписиЭкрановНеИзменились |

## Connected Communities

- **Tests +1 dirs · AIUsageDayModel** (1 cross-edges)
- **Tests +2 dirs · date** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-362")
explore(operation:"context", task:"understand Features/Planner +3 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
