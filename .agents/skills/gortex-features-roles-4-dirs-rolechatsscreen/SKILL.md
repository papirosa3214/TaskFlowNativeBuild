---
name: gortex-features-roles-4-dirs-rolechatsscreen
description: "Work in the Features/Roles +4 dirs · RoleChatsScreen area — 372 symbols across 7 files (86% cohesion)"
---

# Features/Roles +4 dirs · RoleChatsScreen

372 symbols | 7 files | 86% cohesion

> Состав файлов обновлён 27.12.2026 (MAK-331): из списка убраны файлы,
> удалённые ранее (MAK-449). Полные числа символов и связей пересчитает
> `gortex init --skills` при следующей генерации скиллов.

## When to Use

Use this skill when working on files in:
- `Sources/Core/Models/ChatSection.swift`
- `Sources/Core/Models/RoleChat.swift`
- `Sources/Core/Networking/APIClient+LocalSync.swift`
- `Sources/Core/Networking/APIClient+RoleChats.swift`
- `Sources/Core/Store/LocalStore.swift`
- `Sources/Features/Roles/ChatSectionsView.swift`
- `Sources/Features/Roles/ChatStoriesHeader.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/Core/Models/ChatSection.swift` | ChatSection, section, ChatSectionEnvelope, sections, ChatSectionsEnvelope, ... |
| `Sources/Core/Models/RoleChat.swift` | RoleChat, archivedAt, slots, createdBy, members, ... |
| `Sources/Core/Networking/APIClient+LocalSync.swift` | RoleChatsSyncEnvelope, chats |
| `Sources/Core/Networking/APIClient+RoleChats.swift` | roleChats, response, chatSections, RoleChatEnvelope, chat |
| `Sources/Core/Store/LocalStore.swift` | chats, chat |
| `Sources/Features/Roles/ChatSectionsView.swift` | remove, confirmRemoval, body, dismiss, saving, ... |
| `Sources/Features/Roles/ChatStoriesHeader.swift` | ChatStoryName, protectedCollapse, font, shown, c, ... |

## Connected Communities

- **Core/Models +4 dirs · RoleChatMessage** (2 cross-edges)
- **Features/Roles · frame** (2 cross-edges)
- **Core/Networking +11 dirs** (2 cross-edges)
- **Features/Roles · AgentProfileScreen** (1 cross-edges)
- **Features/Roles +1 dirs · insertIncoming** (1 cross-edges)
- **Features/Roles · RoleChatTranscript** (1 cross-edges)
- **Tests +1 dirs · record** (1 cross-edges)
- **Features/Roles +5 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-370")
explore(operation:"context", task:"understand Features/Roles +4 dirs · RoleChatsScreen", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
