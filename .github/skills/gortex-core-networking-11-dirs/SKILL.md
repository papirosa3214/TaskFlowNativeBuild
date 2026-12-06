---
name: gortex-core-networking-11-dirs
description: "Work in the Core/Networking +11 dirs area — 634 symbols across 85 files (80% cohesion)"
---

# Core/Networking +11 dirs

634 symbols | 85 files | 80% cohesion

## When to Use

Use this skill when working on files in:
- `Packages/NewChatCore/Sources/NewChatCore/JSONValue.swift`
- `Packages/NewChatCore/Sources/NewChatCore/MessageBlockKindV1.swift`
- `Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift`
- `Packages/NewChatCore/Tests/NewChatCoreTests/JSONValueParsingTests.swift`
- `Sources/Chat/Feed/ChatRichContent.swift`
- `Sources/Core/Common/APIError.swift`
- `Sources/Core/DeviceOpProtocol.swift`
- `Sources/Core/DeviceOpsChannel.swift`
- `Sources/Core/Models/AgentComponent.swift`
- `Sources/Core/Models/ChatSection.swift`
- `Sources/Core/Models/ChatServerBlock.swift`
- `Sources/Core/Models/ClawhubSkill.swift`
- `Sources/Core/Models/MailIntegration.swift`
- `Sources/Core/Models/Note.swift`
- `Sources/Core/Models/RoleChatDiscussion.swift`
- `Sources/Core/Models/RoleComposio.swift`
- `Sources/Core/Models/Subtask.swift`
- `Sources/Core/Networking/APIClient+AIPrompts.swift`
- `Sources/Core/Networking/APIClient+Activity.swift`
- `Sources/Core/Networking/APIClient+AgentDetails.swift`
- `Sources/Core/Networking/APIClient+AgentProfile.swift`
- `Sources/Core/Networking/APIClient+Agents.swift`
- `Sources/Core/Networking/APIClient+Attachments.swift`
- `Sources/Core/Networking/APIClient+Auth.swift`
- `Sources/Core/Networking/APIClient+ChatFiles.swift`
- `Sources/Core/Networking/APIClient+ChatThreadResources.swift`
- `Sources/Core/Networking/APIClient+ClawhubSkills.swift`
- `Sources/Core/Networking/APIClient+CollaborationPlan.swift`
- `Sources/Core/Networking/APIClient+ComposerStatus.swift`
- `Sources/Core/Networking/APIClient+Composio.swift`
- `Sources/Core/Networking/APIClient+Coordination.swift`
- `Sources/Core/Networking/APIClient+Directory.swift`
- `Sources/Core/Networking/APIClient+EntitySync.swift`
- `Sources/Core/Networking/APIClient+Escalation.swift`
- `Sources/Core/Networking/APIClient+Executors.swift`
- `Sources/Core/Networking/APIClient+GoogleIntegrations.swift`
- `Sources/Core/Networking/APIClient+Jev.swift`
- `Sources/Core/Networking/APIClient+Knowledge.swift`
- `Sources/Core/Networking/APIClient+LinearImport.swift`
- `Sources/Core/Networking/APIClient+LiveActivity.swift`
- `Sources/Core/Networking/APIClient+MCP.swift`
- `Sources/Core/Networking/APIClient+MailIntegration.swift`
- `Sources/Core/Networking/APIClient+Memory.swift`
- `Sources/Core/Networking/APIClient+MemoryBanks.swift`
- `Sources/Core/Networking/APIClient+Mission.swift`
- `Sources/Core/Networking/APIClient+NoteTasks.swift`
- `Sources/Core/Networking/APIClient+Notes.swift`
- `Sources/Core/Networking/APIClient+NotesJournal.swift`
- `Sources/Core/Networking/APIClient+Notifications.swift`
- `Sources/Core/Networking/APIClient+OwnerCommand.swift`
- `Sources/Core/Networking/APIClient+OwnerControls.swift`
- `Sources/Core/Networking/APIClient+ProjectFiles.swift`
- `Sources/Core/Networking/APIClient+Projects.swift`
- `Sources/Core/Networking/APIClient+PromptSnippets.swift`
- `Sources/Core/Networking/APIClient+Reports.swift`
- `Sources/Core/Networking/APIClient+Reviews.swift`
- `Sources/Core/Networking/APIClient+RoleChats.swift`
- `Sources/Core/Networking/APIClient+RoleRunJobs.swift`
- `Sources/Core/Networking/APIClient+Roles.swift`
- `Sources/Core/Networking/APIClient+Runtime.swift`
- `Sources/Core/Networking/APIClient+Schedules.swift`
- `Sources/Core/Networking/APIClient+SecretaryVoice.swift`
- `Sources/Core/Networking/APIClient+Secrets.swift`
- `Sources/Core/Networking/APIClient+ServerInterventions.swift`
- `Sources/Core/Networking/APIClient+ServerSettings.swift`
- `Sources/Core/Networking/APIClient+Subtasks.swift`
- `Sources/Core/Networking/APIClient+SystemControl.swift`
- `Sources/Core/Networking/APIClient+TaskMerge.swift`
- `Sources/Core/Networking/APIClient+TaskOutcome.swift`
- `Sources/Core/Networking/APIClient+TaskPreparation.swift`
- `Sources/Core/Networking/APIClient+Tasks.swift`
- `Sources/Core/Networking/APIClient+ToolResults.swift`
- `Sources/Core/Networking/APIClient+Webhooks.swift`
- `Sources/Core/Networking/APIClient.swift`
- `Sources/Core/Networking/APIEndpoint.swift`
- `Sources/Core/Networking/ResponseCache.swift`
- `Sources/Features/Projects/ProjectNotesSection.swift`
- `Sources/Features/Roles/RoleChatRoomScreen.swift`
- `Sources/Features/Roles/RoleInstructionEditor.swift`
- `Sources/Features/Settings/LinearImportScreen.swift`
- `Sources/Features/Tasks/TaskFormViewModel.swift`
- `Tests/AttentionApiPathTests.swift`
- `Tests/ComposioScreenCacheTests.swift`
- `Tests/RoutinesLoadingTests.swift`
- `Tests/ServerSettingsTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Packages/NewChatCore/Sources/NewChatCore/JSONValue.swift` | JSONValue, jsonText, object, parse, subscript, ... |
| `Packages/NewChatCore/Sources/NewChatCore/MessageBlockKindV1.swift` | allowedActions, MessageInteractiveV1, MessageInteractiveV1.<init>, caption |
| `Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift` | jsonValue, object, jsonValue, jsonValue |
| `Packages/NewChatCore/Tests/NewChatCoreTests/JSONValueParsingTests.swift` | value, JSONValueParsingTests, text, source, prefixes, ... |
| `Sources/Chat/Feed/ChatRichContent.swift` | table |
| `Sources/Core/Common/APIError.swift` | ok, transport, candidates, forbidden, APIErrorBody, ... |
| `Sources/Core/DeviceOpProtocol.swift` | DeviceOpRequest.<init>, v, DeviceOpRequest.<init>, arguments, DeviceOpRequest, ... |
| `Sources/Core/DeviceOpsChannel.swift` | arguments, type, op, DeviceOpEnvelope, v, ... |
| `Sources/Core/Models/AgentComponent.swift` | kind, name, propsJSON, props, AgentComponent |
| `Sources/Core/Models/ChatSection.swift` | ChatSectionUpdate, name, chat_ids |
| `Sources/Core/Models/ChatServerBlock.swift` | ChatServerBlock.<init> |
| `Sources/Core/Models/ClawhubSkill.swift` | ref, note, role, name, summaryText, ... |
| `Sources/Core/Models/MailIntegration.swift` | MailTrustedList, items |
| `Sources/Core/Models/Note.swift` | id, folderId, createdAt, markdown, ApiNote, ... |
| `Sources/Core/Models/RoleChatDiscussion.swift` | awaiting, chatID, messages, subtaskID, RoleChatDiscussion, ... |
| `Sources/Core/Models/RoleComposio.swift` | ComposioAuthorization, url |
| `Sources/Core/Models/Subtask.swift` | ApiSubtask.<init> |
| `Sources/Core/Networking/APIClient+AIPrompts.swift` | setAIUserPrompt, AIUserPromptUpsertRequest, aiUserPrompts, prompt |
| `Sources/Core/Networking/APIClient+Activity.swift` | taskActivity |
| `Sources/Core/Networking/APIClient+AgentDetails.swift` | updateAgentModel, RotatedAgentToken, apiToken, body, connectMcpServer, ... |
| `Sources/Core/Networking/APIClient+AgentProfile.swift` | uploadAgentAvatar, renameAgentFixed, inviteAgentFixed, deleteAgentAvatar |
| `Sources/Core/Networking/APIClient+Agents.swift` | deleteAgent |
| `Sources/Core/Networking/APIClient+Attachments.swift` | downloadAttachment, deleteAttachment, AvatarUploadResponse, uploadAttachment, uploadAvatar, ... |
| `Sources/Core/Networking/APIClient+Auth.swift` | body, token, me, user, issueApiToken, ... |
| `Sources/Core/Networking/APIClient+ChatFiles.swift` | chatFileText, resolveChatFile |
| `Sources/Core/Networking/APIClient+ChatThreadResources.swift` | chatThreadResources, chatThreadArtifact, chatThreadFiles |
| `Sources/Core/Networking/APIClient+ClawhubSkills.swift` | result, clawhubSkillCard, body, installClawhubSkill, clawhubSkills |
| `Sources/Core/Networking/APIClient+CollaborationPlan.swift` | suggested, CollaborationPlanFanoutResult, branchSnapshot, choice, branch_snapshot, ... |
| `Sources/Core/Networking/APIClient+ComposerStatus.swift` | sendQueuedNow, removeQueued, chatComposerStatus |
| `Sources/Core/Networking/APIClient+Composio.swift` | roleComposio, saveRoleComposio, composioDeleteAccount, authorizeRoleComposio, body, ... |
| `Sources/Core/Networking/APIClient+Coordination.swift` | fetchAttemptResolution, fetchCoordinationMetrics, restartCoordinationStep, fetchSubtaskResolution, fetchTaskResolutions |
| `Sources/Core/Networking/APIClient+Directory.swift` | preview, notes, DirectoryNoteSummary, createdAt, DirectoryNotesResponse, ... |
| `Sources/Core/Networking/APIClient+EntitySync.swift` | entityChanges |
| `Sources/Core/Networking/APIClient+Escalation.swift` | warning, escalationPreview, escalationRule, EscalationSaveResult, saveEscalationRule |
| `Sources/Core/Networking/APIClient+Executors.swift` | taskContextObservability, taskExecutorSummary |
| `Sources/Core/Networking/APIClient+GoogleIntegrations.swift` | googleAuthURL, updateGoogleListId, settings, presentationAnchor, url, ... |
| `Sources/Core/Networking/APIClient+Jev.swift` | jevSettings, thoughtReviewMinConfidence, hasApiKey, planProfileEnabled, memoryRecallEnabled, ... |
| `Sources/Core/Networking/APIClient+Knowledge.swift` | moveKnowledgeSection, knowledgeDocumentStatus, embedReadiness, renameKnowledgeSection, deleteKnowledgeSection, ... |
| `Sources/Core/Networking/APIClient+LinearImport.swift` | enabled, linearSourceProjects, setLinearAutoImport, importLinear, LinearAutoImportState, ... |
| `Sources/Core/Networking/APIClient+LiveActivity.swift` | dropLiveActivityToken, registerLiveActivityToken |
| `Sources/Core/Networking/APIClient+MCP.swift` | mcpManifest |
| `Sources/Core/Networking/APIClient+MailIntegration.swift` | deleteMailTrustedSender, deleteMailAccount, mailTrustedSenders, addMailTrustedSender, body, ... |
| `Sources/Core/Networking/APIClient+Memory.swift` | body, memory, updateMemory, deleteMemory, uploadMemoryFile, ... |
| `Sources/Core/Networking/APIClient+MemoryBanks.swift` | memoryBrowse, exportEssence, memoryAgents, memoryEssence |
| `Sources/Core/Networking/APIClient+Mission.swift` | assertionCoverage |
| `Sources/Core/Networking/APIClient+NoteTasks.swift` | body, structureDraft |
| `Sources/Core/Networking/APIClient+Notes.swift` | body, markdownDocument, createNote, Response, patchNote, ... |
| `Sources/Core/Networking/APIClient+NotesJournal.swift` | body, deleteNote, journalAssist |
| `Sources/Core/Networking/APIClient+Notifications.swift` | deleteNotification |
| `Sources/Core/Networking/APIClient+OwnerCommand.swift` | runOwnerCommand |
| `Sources/Core/Networking/APIClient+OwnerControls.swift` | OwnerRestartAck, blocked, OwnerResumeResult, activeRuns, runPlanStep, ... |
| `Sources/Core/Networking/APIClient+ProjectFiles.swift` | projectFile, projectFiles |
| `Sources/Core/Networking/APIClient+Projects.swift` | permanentlyDeleteProject, deleteProject, patchProject, restoreProject, body, ... |
| `Sources/Core/Networking/APIClient+PromptSnippets.swift` | createPromptSnippet, deletePromptSnippet, updatePromptSnippet, importPromptSnippets |
| `Sources/Core/Networking/APIClient+Reports.swift` | noteID, title, TaskReportsResponse, createdAtDate, createdAt, ... |
| `Sources/Core/Networking/APIClient+Reviews.swift` | taskResultVersions, approveCurrentTaskVersion, recordTaskReview |
| `Sources/Core/Networking/APIClient+RoleChats.swift` | compactRoleChatSession, markRoleChatRead, renameRoleChat, title, CreateRoleChatBody, ... |
| `Sources/Core/Networking/APIClient+RoleRunJobs.swift` | cancelRoleRunJob, retryRoleRunJob |
| `Sources/Core/Networking/APIClient+Roles.swift` | roleIntegrations, roleInstructionHistory, mutateRoleInstruction, invalidateRoles, createRole, ... |
| `Sources/Core/Networking/APIClient+Runtime.swift` | setFailover, runtimeStatus, role, cancelProviderAuth, startProviderAuth, ... |
| `Sources/Core/Networking/APIClient+Schedules.swift` | deleteSchedule, createSchedule, patchSchedule, schedulePreview, runScheduleNow |
| `Sources/Core/Networking/APIClient+SecretaryVoice.swift` | room, secretaryVoiceToken, url, token, SecretaryVoiceToken, ... |
| `Sources/Core/Networking/APIClient+Secrets.swift` | deleteSecret, revealSecret, saveSecret |
| `Sources/Core/Networking/APIClient+ServerInterventions.swift` | serverInterventions |
| `Sources/Core/Networking/APIClient+ServerSettings.swift` | actual, resetServerSetting, values, value, order, ... |
| `Sources/Core/Networking/APIClient+Subtasks.swift` | body, deleteSubtask, createComment, createSubtask, setSubtaskHost, ... |
| `Sources/Core/Networking/APIClient+SystemControl.swift` | mode, manual, SystemToggleBody, updateTaskIntakeMode, mode, ... |
| `Sources/Core/Networking/APIClient+TaskMerge.swift` | taskCodeChanges, mergeQueue, rollBackMerge |
| `Sources/Core/Networking/APIClient+TaskOutcome.swift` | pushNoteToKnowledge, taskOutcome |
| `Sources/Core/Networking/APIClient+TaskPreparation.swift` | submit, question, taskPreparation, retryTaskPreparation, description, ... |
| `Sources/Core/Networking/APIClient+Tasks.swift` | permanentlyDeleteTask, patchTask, startDraft, agentRules, StructureTaskRequest, ... |
| `Sources/Core/Networking/APIClient+ToolResults.swift` | toolResult |
| `Sources/Core/Networking/APIClient+Webhooks.swift` | wakeConfirmed, saveWebhook, testWebhook, error, deleteWebhook, ... |
| `Sources/Core/Networking/APIClient.swift` | get, uploadRaw, requestVoid, notFoundMessage, request, ... |
| `Sources/Core/Networking/APIEndpoint.swift` | APIEndpoint, url |
| `Sources/Core/Networking/ResponseCache.swift` | data, removeAll, fileURL, store, key |
| `Sources/Features/Projects/ProjectNotesSection.swift` | detach, attach, load, createAndAttach, addNote |
| `Sources/Features/Roles/RoleChatRoomScreen.swift` | workPlanEvent, discussionStatus |
| `Sources/Features/Roles/RoleInstructionEditor.swift` | mutate |
| `Sources/Features/Settings/LinearImportScreen.swift` | LinearImportClientError, errorDescription, workspaceChanged, preparation |
| `Sources/Features/Tasks/TaskFormViewModel.swift` | saveEdit |
| `Tests/AttentionApiPathTests.swift` | testEndpointPathHasNoApiPrefix, testUrlGetsExactlyOneApiPrefix, url, testPathWithApiPrefixWouldDoubleIt, AttentionApiPathTests, ... |
| `Tests/ComposioScreenCacheTests.swift` | composioLinkAccount |
| `Tests/RoutinesLoadingTests.swift` | patchSchedule |
| `Tests/ServerSettingsTests.swift` | testUpdateBodyKeepsBooleanAndNumberTypes |

## Connected Communities

- **Core/Networking +3 dirs · encode** (5 cross-edges)
- **Tests +14 dirs** (5 cross-edges)
- **Sources/NewChatCore · JSONValueParser** (1 cross-edges)
- **Tests +11 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-250")
explore(operation:"context", task:"understand Core/Networking +11 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
