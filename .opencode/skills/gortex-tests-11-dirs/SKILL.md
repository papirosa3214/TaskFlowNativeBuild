---
name: gortex-tests-11-dirs
description: "Work in the Tests +11 dirs area — 470 symbols across 29 files (83% cohesion)"
---

# Tests +11 dirs

470 symbols | 29 files | 83% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/App/Navigation/RootShellView.swift`
- `Sources/Chat/Feed/ChatRichContent.swift`
- `Sources/Chat/Output/ChatStructuredOutputView.swift`
- `Sources/Chat/Output/RoleReplyMarkdown.swift`
- `Sources/Core/Models/ChatServerBlock.swift`
- `Sources/Core/Models/ChecklistKeyRule.swift`
- `Sources/Core/Models/NoteDocument.swift`
- `Sources/Core/Networking/APIClient+Tasks.swift`
- `Sources/Core/Text/MarkdownParseCache.swift`
- `Sources/Core/Text/MarkdownParser.swift`
- `Sources/Features/Knowledge/NoteBlockTextView.swift`
- `Sources/Features/Knowledge/NoteEditorViewModel.swift`
- `Sources/Features/Markdown/BlockDocumentEditor.swift`
- `Sources/Features/Markdown/MarkdownDocumentRenderer.swift`
- `Sources/Features/Markdown/MarkdownText.swift`
- `Sources/Features/Roles/RoleChatRoomScreen.swift`
- `Sources/Features/Roles/RoleLiveTurnView.swift`
- `Sources/Features/Tasks/Fields/SubtaskFormFieldView.swift`
- `Sources/Features/Tasks/TaskArchiveScreen.swift`
- `Sources/Features/Tasks/TaskCardContent.swift`
- `Sources/Features/Tasks/TaskFormScreen.swift`
- `Sources/Features/Tasks/TaskFormViewModel.swift`
- `Tests/ChatServerBlockTests.swift`
- `Tests/MarkdownEncoderTests.swift`
- `Tests/MarkdownParseIncrementalTests.swift`
- `Tests/NoteDocumentSerializationTests.swift`
- `Tests/TaskFormQuietReloadTests.swift`
- `Tests/TaskReviewTests.swift`
- `Tests/TaskStructureTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/App/Navigation/RootShellView.swift` | openQuickAddTask |
| `Sources/Chat/Feed/ChatRichContent.swift` | half, runs, length, runs, ChatRichSegment, ... |
| `Sources/Chat/Output/ChatStructuredOutputView.swift` | prefersServerHtml, commandBlock, tableBlock |
| `Sources/Chat/Output/RoleReplyMarkdown.swift` | charactersAfterSegments, previewSegments, widgetKey, charactersAfter, segmentKeys |
| `Sources/Core/Models/ChatServerBlock.swift` | blocks |
| `Sources/Core/Models/ChecklistKeyRule.swift` | item |
| `Sources/Core/Models/NoteDocument.swift` | rowNodes, NoteBlock, itemContent, bold, fromServer, ... |
| `Sources/Core/Networking/APIClient+Tasks.swift` | title, subtasks, description, dueDate, StructuredTask, ... |
| `Sources/Core/Text/MarkdownParseCache.swift` | reset, stamp, storedCharacters, characterLimit, entryLimit, ... |
| `Sources/Core/Text/MarkdownParser.swift` | parseParagraph, encode, parseIncremental, isBlockStart, indent, ... |
| `Sources/Features/Knowledge/NoteBlockTextView.swift` | insertPlainParagraph |
| `Sources/Features/Knowledge/NoteEditorViewModel.swift` | blocksFromAIText |
| `Sources/Features/Markdown/BlockDocumentEditor.swift` | insertHorizontalRule |
| `Sources/Features/Markdown/MarkdownDocumentRenderer.swift` | chatGroup, listItem, quote, numbers, paragraph, ... |
| `Sources/Features/Markdown/MarkdownText.swift` | runs, splitRuns |
| `Sources/Features/Roles/RoleChatRoomScreen.swift` | roleChatPrepared |
| `Sources/Features/Roles/RoleLiveTurnView.swift` | roleLivePrepared |
| `Sources/Features/Tasks/Fields/SubtaskFormFieldView.swift` | id, SubtaskDraft.<init>, blocks, SubtaskDraft, title |
| `Sources/Features/Tasks/TaskArchiveScreen.swift` | loadArchive |
| `Sources/Features/Tasks/TaskCardContent.swift` | toggleDictation, ownerActionMenuItems, isBlank, insertSubtaskRow, startLinkedTaskQuickAdd, ... |
| `Sources/Features/Tasks/TaskFormScreen.swift` | TaskFormScreen.<init> |
| `Sources/Features/Tasks/TaskFormViewModel.swift` | dueDateString, creatorName, loadExecutionStatus, syncLiveActivity, requiresReviewerReview, ... |
| `Tests/ChatServerBlockTests.swift` | testLiveSegmentsFollowShownStart, testTruncatedDocumentCutsByVisibleShare |
| `Tests/MarkdownEncoderTests.swift` | testInlineBold, original, testCodeBlockWithLanguage, runs, testSingleParagraph, ... |
| `Tests/MarkdownParseIncrementalTests.swift` | testКускиТекстаБерутсяИзКэша |
| `Tests/NoteDocumentSerializationTests.swift` | data, decoded, original, testAllListKindsPreserveFollowingNonListBlocks, testNestedListStopsBeforeFollowingTable, ... |
| `Tests/TaskFormQuietReloadTests.swift` | testOpenedDescriptionIsNotAnEdit |
| `Tests/TaskReviewTests.swift` | TaskReviewTests, body, json, testOwnerActionPreservesServerReason, configuration, ... |
| `Tests/TaskStructureTests.swift` | canInit, startLoading, TaskStructureTests, stopLoading, testAPIClient, ... |

## Connected Communities

- **Core/Text · parseInline** (5 cross-edges)
- **Tests +14 dirs** (4 cross-edges)
- **Core/Text · MarkdownCodeSyntax** (3 cross-edges)
- **Core/Models +2 dirs · encode** (2 cross-edges)
- **Chat/Output +2 dirs · StructuredOutputBlock** (2 cross-edges)
- **Core/Models · ChecklistKeyRule** (2 cross-edges)
- **Core/Networking +11 dirs** (2 cross-edges)
- **Tests · data** (2 cross-edges)
- **DesignSystem/Theme +4 dirs** (1 cross-edges)
- **Features/Knowledge +4 dirs** (1 cross-edges)
- **Features/Markdown · blocks** (1 cross-edges)
- **Core/Models +4 dirs · TaskAttachmentsController** (1 cross-edges)
- **Core/Models +1 dirs · ChatLiveBlockRegistry** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-124")
explore(operation:"context", task:"understand Tests +11 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
