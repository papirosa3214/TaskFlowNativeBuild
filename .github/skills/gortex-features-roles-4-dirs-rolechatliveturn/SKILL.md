---
name: gortex-features-roles-4-dirs-rolechatliveturn
description: "Work in the Features/Roles +4 dirs · RoleChatLiveTurn area — 207 symbols across 10 files (80% cohesion)"
---

# Features/Roles +4 dirs · RoleChatLiveTurn

207 symbols | 10 files | 80% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/Chat/Composer/ChatVoiceComposer.swift`
- `Sources/Core/Models/RoleActionPresentation.swift`
- `Sources/Core/Models/RoleChat.swift`
- `Sources/Core/Networking/APIClient+RoleChats.swift`
- `Sources/Features/Roles/RoleChatLiveDelta+Turn.swift`
- `Sources/Features/Roles/RoleChatRoomScreen+Previews.swift`
- `Sources/Features/Roles/RoleChatRoomScreen.swift`
- `Sources/Features/Roles/RoleLiveTurnView.swift`
- `Sources/Features/Roles/RoleWorkSheet.swift`
- `Sources/Features/Settings/AppDiagnosticsScreen.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Chat/Composer/ChatVoiceComposer.swift` | responding, previewItems, playbackComplete, text, complete, ... |
| `Sources/Core/Models/RoleActionPresentation.swift` | previewActions, entries, RoleActionPreview, items |
| `Sources/Core/Models/RoleChat.swift` | usage, completed, RoleChatSteps, end, name, ... |
| `Sources/Core/Networking/APIClient+RoleChats.swift` | turns, RoleChatLiveEnvelope, roleChatLive |
| `Sources/Features/Roles/RoleChatLiveDelta+Turn.swift` | liveTurn, liveItem |
| `Sources/Features/Roles/RoleChatRoomScreen+Previews.swift` | thinking, readingPreviewTurn, shakePreviewItems, items, shakePreviewItems, ... |
| `Sources/Features/Roles/RoleChatRoomScreen.swift` | merged, completingTurns, runShakePreview, liveTurns |
| `Sources/Features/Roles/RoleLiveTurnView.swift` | pacer, minimal, animate, isStreaming, storageKey, ... |
| `Sources/Features/Roles/RoleWorkSheet.swift` | items, stepCount, body, stepDetailLoader, body, ... |
| `Sources/Features/Settings/AppDiagnosticsScreen.swift` | body, complete, AppDiagnosticsStreamPreview |

## Connected Communities

- **Tests +4 dirs · RoleLiveTextPacer** (4 cross-edges)
- **Features/Roles · frame** (3 cross-edges)
- **Features/Roles · AgentProfileScreen** (1 cross-edges)
- **Tests +11 dirs** (1 cross-edges)
- **Features/Roles +1 dirs · RoleTranslationChunks** (1 cross-edges)
- **Core/Networking +11 dirs** (1 cross-edges)
- **Features/Roles +1 dirs · insertIncoming** (1 cross-edges)
- **Features/Roles · RoleLiveSegment** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-546")
explore(operation:"context", task:"understand Features/Roles +4 dirs · RoleChatLiveTurn", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
