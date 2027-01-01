---
name: gortex-features-chatv1-4-dirs
description: "Work in the Features/ChatV1 +4 dirs area — 186 symbols across 10 files (82% cohesion)"
---

# Features/ChatV1 +4 dirs

186 symbols | 10 files | 82% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Chat/Composer/ChatVoiceComposer.swift`
- `Sources/Core/Models/ChatComposerControls.swift`
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift`
- `Sources/Features/ChatV1/ChatV1ComposerPolicy.swift`
- `Sources/Features/ChatV1/ChatV1ComposerSession.swift`
- `Sources/Features/ChatV1/ChatV1HistoryLoading.swift`
- `Sources/Features/ChatV1/ChatV1ThreadMenu.swift`
- `Tests/ChatComposerControlsTests.swift`
- `Tests/ChatComposerLayoutTests.swift`
- `Tests/ChatV1ComposerPolicyTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Chat/Composer/ChatVoiceComposer.swift` | sessionAvailableWorkModes, glyphModeMenu, availableModes |
| `Sources/Core/Models/ChatComposerControls.swift` | composerTitle, available, ChatComposerPolicy, actionIcon, symbol, ... |
| `Sources/Features/ChatV1/ChatV1ChatScreen.swift` | composerAccessories, isSending, chat, isBranching, composerAvailableHeight, ... |
| `Sources/Features/ChatV1/ChatV1ComposerPolicy.swift` | chromeSignal, acceptedSendIsQueued, ChromeSignal, isReadOnly, modeStorageKey, ... |
| `Sources/Features/ChatV1/ChatV1ComposerSession.swift` | takePendingAttachment |
| `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` | loadAndSave |
| `Sources/Features/ChatV1/ChatV1ThreadMenu.swift` | chatV1ThreadMenu |
| `Tests/ChatComposerControlsTests.swift` | testCompactModePresentationPreservesAvailableModes, testAssistantResearchAndChatOnlyPolicyDoesNotAffectOtherRoles |
| `Tests/ChatComposerLayoutTests.swift` | testResearchModeAllowedOnlyForResearcherAndSecretary, testHiddenResearchRestoresToWork, testThreeWorkModesInSessionWindow |
| `Tests/ChatV1ComposerPolicyTests.swift` | testModeStorageKeyIsTheSameAsOldScreen, testForeignDirectRoomIsReadOnly, testGroupAndTaskRoomsAreWritable, testQueuedSendStaysOutOfTheFeed, testTextIsSendable, ... |

## Connected Communities

- **Features/ChatV1 +1 dirs · ChatV1LiveStore** (2 cross-edges)
- **Features/ChatV1 +2 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-476")
explore(operation:"context", task:"understand Features/ChatV1 +4 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
