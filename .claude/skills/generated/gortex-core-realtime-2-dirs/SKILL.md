---
name: gortex-core-realtime-2-dirs
description: "Work in the Core/Realtime +2 dirs area — 167 symbols across 10 files (89% cohesion)"
---

# Core/Realtime +2 dirs

167 symbols | 10 files | 89% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Core/ClientLog.swift`
- `Sources/Core/Realtime/RealtimeClient.swift`
- `Sources/Core/Realtime/RealtimeObserverSlot.swift`
- `Sources/Core/Realtime/RoleChatLiveDelta.swift`
- `Sources/Core/Realtime/TaskLiveDeltaRouter.swift`
- `Sources/Core/Realtime/TaskRevisions.swift`
- `Tests/RealtimeConnectionAcceptanceTests.swift`
- `Tests/RealtimeObserverTests.swift`
- `Tests/TaskLiveDeltaRouterTests.swift`
- `Tests/TaskRevisionsTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/ClientLog.swift` | flush, add, lines, Body, ClientLog, ... |
| `Sources/Core/Realtime/RealtimeClient.swift` | diagnosticSocketID, deinit, data, components, addChatObserver, ... |
| `Sources/Core/Realtime/RealtimeObserverSlot.swift` | RealtimeObserverSlot, token, replace, isActive, clear |
| `Sources/Core/Realtime/RoleChatLiveDelta.swift` | type, start, turnID, seq, RoleChatLiveDelta, ... |
| `Sources/Core/Realtime/TaskLiveDeltaRouter.swift` | Action, drop, pass, route, fallBack, ... |
| `Sources/Core/Realtime/TaskRevisions.swift` | revision, TaskRevisions, activity, taskChanged, connected, ... |
| `Tests/RealtimeConnectionAcceptanceTests.swift` | RealtimeConnectionAcceptanceTests, client, testUnauthorizedFrameDoesNotConfirmConnection, testOrdinaryEventDoesNotReplaceHandshake, testConnectedHandshakeConfirmsConnection |
| `Tests/RealtimeObserverTests.swift` | legacy, firstID, testRemovingObserverKeepsOthersAlive, testSeveralObserversGetSameEvent, second, ... |
| `Tests/TaskLiveDeltaRouterTests.swift` | ids, testGapFallsBackToOldSnapshots, testStartPatchEndShowTurnAndSilenceOldSnapshots, event, TaskLiveDeltaRouterTests, ... |
| `Tests/TaskRevisionsTests.swift` | revisions, testReconnectAloneDoesNotWakeCards, testUnknownCatchUpWakesEveryCard, testCatchUpWakesOnlyChangedCards, testTaskEventWakesTaskAndParent, ... |

## Connected Communities

- **Core/Realtime · parse** (2 cross-edges)
- **Tests · ActivityLoadingProtocol** (1 cross-edges)
- **Tests +14 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-254")
explore(operation:"context", task:"understand Core/Realtime +2 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
