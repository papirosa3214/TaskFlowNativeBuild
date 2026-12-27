---
name: gortex-tests-4-dirs-rolelivetextpacer
description: "Work in the Tests +4 dirs · RoleLiveTextPacer area — 204 symbols across 12 files (88% cohesion)"
---

# Tests +4 dirs · RoleLiveTextPacer

204 symbols | 12 files | 88% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Chat/Output/ToolResultArtifactSheet.swift`
- `Sources/Core/Models/RoleChat.swift`
- `Sources/Core/Models/TaskCodeChanges.swift`
- `Sources/Features/ChatV1/ChatV1ActionsGroupView.swift`
- `Sources/Features/ChatV1/ChatV1ActivityBlockView.swift`
- `Sources/Features/ChatV1/ChatV1StepPresentation.swift`
- `Sources/Features/Roles/RoleLiveTurnView.swift`
- `Tests/ChatMessageV1RenderBridgeTests.swift`
- `Tests/ChatServerBlockTests.swift`
- `Tests/RoleChatComposerTests.swift`
- `Tests/RoleChatLiveTurnTests.swift`
- `Tests/TaskCreatedStampTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Chat/Output/ToolResultArtifactSheet.swift` | ToolResultArtifactRequest, id |
| `Sources/Core/Models/RoleChat.swift` | tool, oldTexts, desired, container, RoleChatThinking, ... |
| `Sources/Core/Models/TaskCodeChanges.swift` | added, Status, Status.<init>, raw |
| `Sources/Features/ChatV1/ChatV1ActionsGroupView.swift` | item, legacyStatus |
| `Sources/Features/ChatV1/ChatV1ActivityBlockView.swift` | hasText, artifact, body, thinkingExpanded, stepFullOutput, ... |
| `Sources/Features/ChatV1/ChatV1StepPresentation.swift` | ChatV1StepPresentation, resolve, running |
| `Sources/Features/Roles/RoleLiveTurnView.swift` | RoleThinkingLiveRow.<init>, hasText, thinking, body, maxHeight, ... |
| `Tests/ChatMessageV1RenderBridgeTests.swift` | testClosedStepNeverFallsBackToRunning |
| `Tests/ChatServerBlockTests.swift` | testPacerSplitsByServerBlocksWithoutSearchingFences |
| `Tests/RoleChatComposerTests.swift` | testFinalSnapshotDoesNotSkipUnrevealedText |
| `Tests/RoleChatLiveTurnTests.swift` | ended, prefix, обычные, emptyThinking, testRevealedActionsSurviveRemovalFromSnapshot, ... |
| `Tests/TaskCreatedStampTests.swift` | testStampFontHasNoGapsAroundPunctuation, advance |

## Connected Communities

- **Tests +14 dirs** (3 cross-edges)
- **Features/Roles +4 dirs · RoleChatLiveTurn** (1 cross-edges)
- **Core/Models +1 dirs · ChatLiveBlockRegistry** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-588")
explore(operation:"context", task:"understand Tests +4 dirs · RoleLiveTextPacer", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
