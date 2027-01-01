---
name: gortex-chat-composer-5-dirs
description: "Work in the Chat/Composer +5 dirs area — 313 symbols across 8 files (89% cohesion)"
---

# Chat/Composer +5 dirs

313 symbols | 8 files | 89% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Chat/Composer/ChatComposerRoleControls.swift`
- `Sources/Chat/Composer/ChatVoiceComposer.swift`
- `Sources/Chat/Composer/GlyphFlight.swift`
- `Sources/Chat/Composer/GlyphMoundCanvas.swift`
- `Sources/Core/Speech/DictationEngine.swift`
- `Sources/Core/Speech/DictationPreviewText.swift`
- `Tests/RoleChatComposerTests.swift`
- `VoiceMessageLab/Domain/VoiceMessage.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Chat/Composer/ChatComposerRoleControls.swift` | pressedAt, firedHold, touchActive, body, onHold, ... |
| `Sources/Chat/Composer/ChatVoiceComposer.swift` | body, startVoiceRecording, scheduleGlyphErrorDismiss, micButton, glyphBaseWordCount, ... |
| `Sources/Chat/Composer/GlyphFlight.swift` | fontSize, containerHeight, minimumTextHeight, spacing, rect, ... |
| `Sources/Chat/Composer/GlyphMoundCanvas.swift` | GlyphMoundBackdrop, flights, scale, height, GlyphWordsView, ... |
| `Sources/Core/Speech/DictationEngine.swift` | transcribing, RecordingState, idle, failed, recording |
| `Sources/Core/Speech/DictationPreviewText.swift` | merged, DictationWordReveal, words, shared |
| `Tests/RoleChatComposerTests.swift` | RoleChatComposerTests, shown, testRepeatedDictationPreservesEditsAndWhitespace, decoder, researcher, ... |
| `VoiceMessageLab/Domain/VoiceMessage.swift` | VoiceMessage, id, waveform, VoiceMessage.<init>, transcript, ... |

## Connected Communities

- **Chat/Composer +1 dirs · GlyphFlight** (1 cross-edges)
- **Tests +14 dirs** (1 cross-edges)
- **Chat/Composer +3 dirs · DictationEngine** (1 cross-edges)
- **Presentation +1 dirs · VoiceMessageLabScreen** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-27")
explore(operation:"context", task:"understand Chat/Composer +5 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
