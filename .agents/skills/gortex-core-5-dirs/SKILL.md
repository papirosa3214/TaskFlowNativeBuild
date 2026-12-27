---
name: gortex-core-5-dirs
description: "Work in the Core +5 dirs area — 170 symbols across 7 files (86% cohesion)"
---

# Core +5 dirs

170 symbols | 7 files | 86% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Core/AppDiagnostics.swift`
- `Sources/Core/DeviceResourceMetrics.swift`
- `Sources/Core/DiagnosticsReport.swift`
- `Sources/Core/Models/TaskMergeQueue.swift`
- `Sources/DesignSystem/Theme/Metrics.swift`
- `Sources/Features/Settings/AppDiagnosticsScreen.swift`
- `Tests/DiagnosticsReportTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/AppDiagnostics.swift` | count |
| `Sources/Core/DeviceResourceMetrics.swift` | lowPowerModeEnabled, appFootprintBytes, batteryLevel, takenAt, DeviceResourceSnapshot, ... |
| `Sources/Core/DiagnosticsReport.swift` | DeviceFact, thermalText, id, percentChange, delta, ... |
| `Sources/Core/Models/TaskMergeQueue.swift` | taskID, id, rows, mode, shortSHA, ... |
| `Sources/DesignSystem/Theme/Metrics.swift` | TFShadow, y, x, color, dropdown, ... |
| `Sources/Features/Settings/AppDiagnosticsScreen.swift` | showsReset, AppDiagnosticsScreen, canRecordBattery, lastDeviceRead, markIcon, ... |
| `Tests/DiagnosticsReportTests.swift` | testDeviceMarksFollowRealThresholds, testLocationEventsAreNeverNormalWhenGrowing, testMarkBandsFollowTheLimit, testBackgroundWorkIsFineOnlyWhenIdle |

## How to Explore

```
analyze(operation:"communities", id:"community-501")
explore(operation:"context", task:"understand Core +5 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
