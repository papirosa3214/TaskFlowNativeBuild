---
name: gortex-designsystem-hints-4-dirs
description: "Work in the DesignSystem/Hints +4 dirs area — 329 symbols across 14 files (93% cohesion)"
---

# DesignSystem/Hints +4 dirs

329 symbols | 14 files | 93% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/DesignSystem/Components/SecretaryVoiceMiniPlayer.swift`
- `Sources/DesignSystem/Hints/HintAnchor.swift`
- `Sources/DesignSystem/Hints/HintCenter.swift`
- `Sources/DesignSystem/Hints/HintModels.swift`
- `Sources/DesignSystem/Hints/HintOverlay.swift`
- `Sources/DesignSystem/Hints/HintScenarios.swift`
- `Sources/Features/Secretary/SecretaryVoiceScreen.swift`
- `Sources/Features/Settings/HintsScreen.swift`
- `Sources/Features/Settings/ServerRestartRow.swift`
- `Sources/Features/Settings/WebhooksScreen.swift`
- `Tests/ChatLiveActivityTests.swift`
- `Tests/ChatV1LiveStoreTests.swift`
- `Tests/CoordinationIntegrationTests.swift`
- `Tests/HintCenterTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/DesignSystem/Components/SecretaryVoiceMiniPlayer.swift` | next, scale, level, personality, stroke, ... |
| `Sources/DesignSystem/Hints/HintAnchor.swift` | id, body, HintAnchorModifier |
| `Sources/DesignSystem/Hints/HintCenter.swift` | tapped, HintCenter.<init>, tryAutoStart, cardFrame, choose, ... |
| `Sources/DesignSystem/Hints/HintModels.swift` | title, title, anchor, id, advancesOnTap, ... |
| `Sources/DesignSystem/Hints/HintOverlay.swift` | hitTest, card, cardY |
| `Sources/DesignSystem/Hints/HintScenarios.swift` | voiceModes, knowledgeCreate, roleActions, changedetection, chatQuestion, ... |
| `Sources/Features/Secretary/SecretaryVoiceScreen.swift` | viewModel, body, inset, maxOffset, offset, ... |
| `Sources/Features/Settings/HintsScreen.swift` | route, titles, scenarioRow, title, routes, ... |
| `Sources/Features/Settings/ServerRestartRow.swift` | ServerRestartViewModel.<init>, restart, errorMessage, api, log, ... |
| `Sources/Features/Settings/WebhooksScreen.swift` | body, dismiss, projects, save, hook, ... |
| `Tests/ChatLiveActivityTests.swift` | testChatLiveActivityHintTargetsChatAndFinishes |
| `Tests/ChatV1LiveStoreTests.swift` | start |
| `Tests/CoordinationIntegrationTests.swift` | testTaskCoordinationHintCompletes |
| `Tests/HintCenterTests.swift` | testAgentPromptSettingsHintCompletes, testMissionControlHintWalksCardButtonToScreen, testRoleActionHintCompletesWithoutChangingWork, testChatQuestionHintCompletes, name, ... |

## Entry Points

- `Tests/HintCenterTests.swift::HintCenterTests.testWebhookHintExplainsGenericReceiverAndOptionalCodexBranch`
- `Sources/DesignSystem/Hints/HintOverlay.swift::HintOverlayView.card`

## Connected Communities

- **Core/Store +1 dirs · applyAndFlush** (2 cross-edges)
- **DesignSystem/Hints** (1 cross-edges)
- **Tests +1 dirs · steps** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-298")
explore(operation:"context", task:"understand DesignSystem/Hints +4 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Tests/HintCenterTests.swift::HintCenterTests.testWebhookHintExplainsGenericReceiverAndOptionalCodexBranch"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
