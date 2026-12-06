---
name: gortex-chat-widgets-2-dirs
description: "Work in the Chat/Widgets +2 dirs area — 334 symbols across 11 files (90% cohesion)"
---

# Chat/Widgets +2 dirs

334 symbols | 11 files | 90% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Chat/Output/ChatChecklistSync.swift`
- `Sources/Chat/Output/ChatWidgetView.swift`
- `Sources/Chat/Output/RoleChartBlock.swift`
- `Sources/Chat/Widgets/WidgetCompareView.swift`
- `Sources/Chat/Widgets/WidgetLayoutVariants.swift`
- `Sources/Chat/Widgets/WidgetMapView.swift`
- `Sources/Chat/Widgets/WidgetSemantics.swift`
- `Sources/Chat/Widgets/WidgetStatusViews.swift`
- `Sources/Chat/Widgets/WidgetTimeViews.swift`
- `Tests/ChatChecklistSyncTests.swift`
- `Tests/ChatRichContentTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Chat/Output/ChatChecklistSync.swift` | widget, ChecklistKey, item |
| `Sources/Chat/Output/ChatWidgetView.swift` | data, progressWidget, binding, body, isDone, ... |
| `Sources/Chat/Output/RoleChartBlock.swift` | accessibilityId, kind, value, roleChartPoints, id, ... |
| `Sources/Chat/Widgets/WidgetCompareView.swift` | leftValue, ink, valueText, data, body, ... |
| `Sources/Chat/Widgets/WidgetLayoutVariants.swift` | scheme, isDone, item, binding, body, ... |
| `Sources/Chat/Widgets/WidgetMapView.swift` | line, body, RouteWidget, data, summary, ... |
| `Sources/Chat/Widgets/WidgetSemantics.swift` | density, color, WidgetEmptyNote, fill, WidgetTone.<init>, ... |
| `Sources/Chat/Widgets/WidgetStatusViews.swift` | body, ink, scheme, scheme, body, ... |
| `Sources/Chat/Widgets/WidgetTimeViews.swift` | body, cell, items, data, weekdays, ... |
| `Tests/ChatChecklistSyncTests.swift` | widget, testItemKeyPrefersExplicitKeyThenIdThenIndex, testWidgetKeyPrefersBlockIdThenPosition |
| `Tests/ChatRichContentTests.swift` | testWidgetDataIsLenient |

## Connected Communities

- **Features/ChatV1 +5 dirs** (1 cross-edges)
- **DesignSystem/Theme +4 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-47")
explore(operation:"context", task:"understand Chat/Widgets +2 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
