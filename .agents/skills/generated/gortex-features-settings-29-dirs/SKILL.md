---
name: gortex-features-settings-29-dirs
description: "Work in the Features/Settings +29 dirs area — 1943 symbols across 132 files (83% cohesion)"
---

# Features/Settings +29 dirs

1943 symbols | 132 files | 83% cohesion

## When to Use

Use this skill when working on files in:
- `Sources/App/Auth/LoginView.swift`
- `Sources/App/Navigation/RouteDestinationView.swift`
- `Sources/Chat/Composer/ChatComposerControlsView.swift`
- `Sources/Chat/Feed/ChatFeedMarks.swift`
- `Sources/Chat/Feed/ChatFeedParts.swift`
- `Sources/Chat/Feed/ChatFeedVirtualList.swift`
- `Sources/Chat/Feed/ChatHandoffCard.swift`
- `Sources/Chat/Output/ChatComposerPill.swift`
- `Sources/Chat/Output/ChatWidgetView.swift`
- `Sources/Chat/Output/ResolutionPlanBlock.swift`
- `Sources/Chat/Output/ToolResultArtifactSheet.swift`
- `Sources/Chat/Widgets/WidgetLayoutVariants.swift`
- `Sources/Chat/Widgets/WidgetStatusViews.swift`
- `Sources/Chat/Widgets/WidgetTimeViews.swift`
- `Sources/Core/Common/SafePasteboard.swift`
- `Sources/Core/Models/CollaborationPlanTemplate.swift`
- `Sources/Core/Networking/APIClient+Directory.swift`
- `Sources/Core/Networking/APIClient+SecretaryVoice.swift`
- `Sources/Core/Networking/APIClient+ServerSettings.swift`
- `Sources/Core/Networking/APIClient+Speech.swift`
- `Sources/Core/Networking/APIClient+TaskPreparation.swift`
- `Sources/DesignSystem/Components/ComposioServiceIcon.swift`
- `Sources/DesignSystem/Components/DirectoryColors.swift`
- `Sources/DesignSystem/Components/DirectoryConfirm.swift`
- `Sources/DesignSystem/Components/TFBadge.swift`
- `Sources/DesignSystem/Components/TFBottomSheet.swift`
- `Sources/DesignSystem/Components/TFButton.swift`
- `Sources/DesignSystem/Components/TFCard.swift`
- `Sources/DesignSystem/Components/TFEmptyState.swift`
- `Sources/DesignSystem/Components/TFInfoHint.swift`
- `Sources/DesignSystem/Components/TFKeyboardControls.swift`
- `Sources/DesignSystem/Components/TFLoading.swift`
- `Sources/DesignSystem/Components/TFMarkdownSourceEditor.swift`
- `Sources/DesignSystem/Components/TFPlainSection.swift`
- `Sources/DesignSystem/Components/TFReplyDraftBar.swift`
- `Sources/DesignSystem/Components/TFSheet.swift`
- `Sources/DesignSystem/Components/TFTaskRow.swift`
- `Sources/DesignSystem/Components/TFTextField.swift`
- `Sources/DesignSystem/Components/TFToggle.swift`
- `Sources/DesignSystem/Components/TaskCardSheet.swift`
- `Sources/DesignSystem/Hints/HintOverlay.swift`
- `Sources/DesignSystem/Theme/Metrics.swift`
- `Sources/DesignSystem/Theme/TFMotion.swift`
- `Sources/Features/Activity/AIUsageScreen.swift`
- `Sources/Features/Activity/ActivityChart.swift`
- `Sources/Features/Activity/ActivityScreen.swift`
- `Sources/Features/ChatV1/ChatV1ActionsGroupView.swift`
- `Sources/Features/ChatV1/ChatV1ActivityBlockView.swift`
- `Sources/Features/ChatV1/ChatV1MessageRow.swift`
- `Sources/Features/ChatV1/ChatV1SessionMarkerView.swift`
- `Sources/Features/Coordination/CoordinationContextViews.swift`
- `Sources/Features/Coordination/CoordinationScreen.swift`
- `Sources/Features/Coordination/ExecutorWindow.swift`
- `Sources/Features/Inbox/AttentionInboxStore.swift`
- `Sources/Features/Inbox/AttentionScreen.swift`
- `Sources/Features/Knowledge/KnowledgeAskSheet.swift`
- `Sources/Features/Knowledge/KnowledgeBaseScreen.swift`
- `Sources/Features/Knowledge/KnowledgeDatasetScreen.swift`
- `Sources/Features/Knowledge/NoteEditorScreen.swift`
- `Sources/Features/Knowledge/NoteExtractedTasksSheet.swift`
- `Sources/Features/Knowledge/NotesScreen.swift`
- `Sources/Features/Markdown/MarkdownDocumentRenderer.swift`
- `Sources/Features/Markdown/MarkdownKeyboardAccessoryBar.swift`
- `Sources/Features/Missions/MissionControlScreen.swift`
- `Sources/Features/Overview/OverviewScreen.swift`
- `Sources/Features/Projects/KnowledgeDatasetPicker.swift`
- `Sources/Features/Projects/ProjectNotesSection.swift`
- `Sources/Features/Roles/AgentRow.swift`
- `Sources/Features/Roles/AgentsScreen.swift`
- `Sources/Features/Roles/ChatStoriesHeader.swift`
- `Sources/Features/Roles/MemoryScreen.swift`
- `Sources/Features/Roles/RoleActionGroup.swift`
- `Sources/Features/Roles/RoleChatDetailsSheet.swift`
- `Sources/Features/Roles/RoleChatListRow.swift`
- `Sources/Features/Roles/RoleChatRoomScreen.swift`
- `Sources/Features/Roles/RoleChatStartView.swift`
- `Sources/Features/Roles/RoleChatVoiceBubble.swift`
- `Sources/Features/Roles/RoleChatsScreen.swift`
- `Sources/Features/Roles/RoleCoordinationCard.swift`
- `Sources/Features/Roles/RoleEditorSheet.swift`
- `Sources/Features/Roles/RoleInstructionEditor.swift`
- `Sources/Features/Roles/RoleLiveTurnView.swift`
- `Sources/Features/Roles/RoleRuntimeContextSheet.swift`
- `Sources/Features/Roles/SkillCatalogScreen.swift`
- `Sources/Features/Routines/RoutineFormScreen.swift`
- `Sources/Features/Routines/RoutinesScreen.swift`
- `Sources/Features/Secretary/SecretaryDraftCard.swift`
- `Sources/Features/ServiceNotifications/NotificationsScreen.swift`
- `Sources/Features/Settings/AppIconPicker.swift`
- `Sources/Features/Settings/ComposioIntegrationsScreen.swift`
- `Sources/Features/Settings/ContextSourcesScreen.swift`
- `Sources/Features/Settings/DevicePairingSheet.swift`
- `Sources/Features/Settings/EditProfileScreen.swift`
- `Sources/Features/Settings/ExternalAppAccessSection.swift`
- `Sources/Features/Settings/FailoverSettingsSection.swift`
- `Sources/Features/Settings/FontSettingsScreen.swift`
- `Sources/Features/Settings/GmailIntegrationCard.swift`
- `Sources/Features/Settings/HintsScreen.swift`
- `Sources/Features/Settings/HintsSettingsSection.swift`
- `Sources/Features/Settings/IntegrationsScreen.swift`
- `Sources/Features/Settings/JevSettingsScreen.swift`
- `Sources/Features/Settings/JevUsageSection.swift`
- `Sources/Features/Settings/LinearImportScreen.swift`
- `Sources/Features/Settings/MemoryObserverSettingsScreen.swift`
- `Sources/Features/Settings/ProviderDetailScreen.swift`
- `Sources/Features/Settings/RemoteMachinesScreen.swift`
- `Sources/Features/Settings/RoleChainSheet.swift`
- `Sources/Features/Settings/RoleModelsSection.swift`
- `Sources/Features/Settings/RuntimeProvidersScreen.swift`
- `Sources/Features/Settings/RuntimeStatusScreen.swift`
- `Sources/Features/Settings/SecretaryVoicePickerScreen.swift`
- `Sources/Features/Settings/ServerRestartRow.swift`
- `Sources/Features/Settings/ServerStatusSection.swift`
- `Sources/Features/Settings/ServiceAccountsScreen.swift`
- `Sources/Features/Settings/SettingsScreen.swift`
- `Sources/Features/Settings/SpeechVoiceSection.swift`
- `Sources/Features/Settings/SystemControlSection.swift`
- `Sources/Features/Settings/TaskflowMemoryScreen.swift`
- `Sources/Features/Settings/VoiceModelsScreen.swift`
- `Sources/Features/Settings/VoiceModelsSupport.swift`
- `Sources/Features/Settings/WebhooksScreen.swift`
- `Sources/Features/Tasks/Detail/CollaborationPlanTemplateOptions.swift`
- `Sources/Features/Tasks/Detail/PlanStepSheets.swift`
- `Sources/Features/Tasks/Detail/TaskCodeChangesViews.swift`
- `Sources/Features/Tasks/Detail/TaskLiveActivityView.swift`
- `Sources/Features/Tasks/Detail/TaskPreparationView.swift`
- `Sources/Features/Tasks/Fields/SubtaskFormFieldView.swift`
- `Sources/Features/Tasks/QuickAddTaskView.swift`
- `Sources/Features/Tasks/Support/TaskToast.swift`
- `Sources/Features/Tasks/TaskArchiveScreen.swift`
- `Sources/Features/Tasks/TaskCardContent.swift`
- `Sources/Features/Tasks/TaskCreateFlow.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Sources/App/Auth/LoginView.swift` | loginForm, minHeight, body, text, showPairing, ... |
| `Sources/App/Navigation/RouteDestinationView.swift` | routeContent |
| `Sources/Chat/Composer/ChatComposerControlsView.swift` | command, row, body, ChatCommandDetailScreen, detailRow, ... |
| `Sources/Chat/Feed/ChatFeedMarks.swift` | body, body, GlassIDIfNeeded, namespace, glassNamespace, ... |
| `Sources/Chat/Feed/ChatFeedParts.swift` | body, fileName, ChatFileChip |
| `Sources/Chat/Feed/ChatFeedVirtualList.swift` | ChatFeedVirtualList.<init> |
| `Sources/Chat/Feed/ChatHandoffCard.swift` | ChatHandoffCard, body, handoff |
| `Sources/Chat/Output/ChatComposerPill.swift` | showsScrollDown, onSendNow, queuedSegment, n, queuedRow, ... |
| `Sources/Chat/Output/ChatWidgetView.swift` | items, isDay, icon, name, WeatherWidget, ... |
| `Sources/Chat/Output/ResolutionPlanBlock.swift` | body, running, plan, continueAction, started, ... |
| `Sources/Chat/Output/ToolResultArtifactSheet.swift` | body, failure, dismiss, api, loadNext, ... |
| `Sources/Chat/Widgets/WidgetLayoutVariants.swift` | fraction, scheme, point, peak, ChartBarRow, ... |
| `Sources/Chat/Widgets/WidgetStatusViews.swift` | value, BarsListRow, item, maxValue, tone, ... |
| `Sources/Chat/Widgets/WidgetTimeViews.swift` | body, TimelineTodayMark |
| `Sources/Core/Common/SafePasteboard.swift` | SafePasteboard, copySecret |
| `Sources/Core/Models/CollaborationPlanTemplate.swift` | CollaborationPlanTemplate, all, title, stages |
| `Sources/Core/Networking/APIClient+Directory.swift` | id, name, folderId, NoteRef, id, ... |
| `Sources/Core/Networking/APIClient+SecretaryVoice.swift` | kore, title, SecretaryVoice, puck, `default`, ... |
| `Sources/Core/Networking/APIClient+ServerSettings.swift` | MemoryObserverStats, outcomeTitle, embedding, counts, days, ... |
| `Sources/Core/Networking/APIClient+Speech.swift` | id, providers, defaultVoice, title, SpeechProvidersResponse, ... |
| `Sources/Core/Networking/APIClient+TaskPreparation.swift` | title, id, Choice, answer, choices |
| `Sources/DesignSystem/Components/ComposioServiceIcon.swift` | ComposioServiceIcon, body, fallback, slug, ComposioServiceIcon.<init> |
| `Sources/DesignSystem/Components/DirectoryColors.swift` | size, selected, colors, DirectoryColorSwatches, allowsCustomColor, ... |
| `Sources/DesignSystem/Components/DirectoryConfirm.swift` | body |
| `Sources/DesignSystem/Components/TFBadge.swift` | text, body, TFDuePill, shape, text, ... |
| `Sources/DesignSystem/Components/TFBottomSheet.swift` | tfBottomSheet |
| `Sources/DesignSystem/Components/TFButton.swift` | icon, TFIconButton.<init>, title, primary, TFButton, ... |
| `Sources/DesignSystem/Components/TFCard.swift` | subtitleStyle, subtitle, iconView, TFCardBorder, fill, ... |
| `Sources/DesignSystem/Components/TFEmptyState.swift` | TFEmptyState.<init>, Variant, img, text, TFEmptyState, ... |
| `Sources/DesignSystem/Components/TFInfoHint.swift` | TFInfoHint, isPresented, text, TFInfoHint.<init>, body |
| `Sources/DesignSystem/Components/TFKeyboardControls.swift` | isRecording, TFDictationLabel.<init>, isTranscribing, TFKeyboardDismissLabel, level, ... |
| `Sources/DesignSystem/Components/TFLoading.swift` | TFLoading, body, body, TFErrorBanner.<init>, text, ... |
| `Sources/DesignSystem/Components/TFMarkdownSourceEditor.swift` | AccessoryContainer.<init>, AccessoryContainer, AccessoryContainer.<init>, accessory |
| `Sources/DesignSystem/Components/TFPlainSection.swift` | value, body, title, body, TFPlainSectionTitle, ... |
| `Sources/DesignSystem/Components/TFReplyDraftBar.swift` | onCancel, body, TFReplyDraftBar, excerpt |
| `Sources/DesignSystem/Components/TFSheet.swift` | TFScreenFill, inSheet, tfSheet, body, tfSheet, ... |
| `Sources/DesignSystem/Components/TFTaskRow.swift` | badge |
| `Sources/DesignSystem/Components/TFTextField.swift` | TFFieldRow.<init>, TFTextField, valueColor, body, body, ... |
| `Sources/DesignSystem/Components/TFToggle.swift` | TFToggle, body, isOn, TFToggle.<init> |
| `Sources/DesignSystem/Components/TaskCardSheet.swift` | taskCardSheetPresentation, body, label, taskCardSheet, id, ... |
| `Sources/DesignSystem/Hints/HintOverlay.swift` | dismiss, HintDocumentSheet, error, body, markdown |
| `Sources/DesignSystem/Theme/Metrics.swift` | TFButtonMetrics, md, screenHorizontal, TFBorder, deliberate, ... |
| `Sources/DesignSystem/Theme/TFMotion.swift` | reduced, settle, tap, standard, fling, ... |
| `Sources/Features/Activity/AIUsageScreen.swift` | modelsSection |
| `Sources/Features/Activity/ActivityChart.swift` | baseline, startComps, dates, donutRing, selectedPointIdx, ... |
| `Sources/Features/Activity/ActivityScreen.swift` | dayRow, summary, days, ActivityScreen, key, ... |
| `Sources/Features/ChatV1/ChatV1ActionsGroupView.swift` | itemView |
| `Sources/Features/ChatV1/ChatV1ActivityBlockView.swift` | stepAnswer |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | body, quickReplyRow, presentation, ChatV1TurnReviewRow, isExpanded, ... |
| `Sources/Features/ChatV1/ChatV1SessionMarkerView.swift` | ChatV1SessionMarkerView, body |
| `Sources/Features/Coordination/CoordinationContextViews.swift` | isExpanded, worked, context, roleTitle, sources, ... |
| `Sources/Features/Coordination/CoordinationScreen.swift` | boardSection |
| `Sources/Features/Coordination/ExecutorWindow.swift` | stepSection, roleSection |
| `Sources/Features/Inbox/AttentionInboxStore.swift` | markSeen |
| `Sources/Features/Inbox/AttentionScreen.swift` | scenePhase, ticketLink, ticketAccent, body, inbox, ... |
| `Sources/Features/Knowledge/KnowledgeAskSheet.swift` | body, sourceLabel, openedNoteID, KnowledgeAskSheet, isQuestionFocused, ... |
| `Sources/Features/Knowledge/KnowledgeBaseScreen.swift` | body, label, systemImage, title, KnowledgeRimButton, ... |
| `Sources/Features/Knowledge/KnowledgeDatasetScreen.swift` | viewBinding, datasetId, title, showDiscardConfirmation, KnowledgeDocumentReader, ... |
| `Sources/Features/Knowledge/NoteEditorScreen.swift` | body, tableGrid, content, title, selection, ... |
| `Sources/Features/Knowledge/NoteExtractedTasksSheet.swift` | isBusy, body, rowView, apiClient, newProjectName, ... |
| `Sources/Features/Knowledge/NotesScreen.swift` | realtime, kebabMenu, parts, body, alternateDateOrder, ... |
| `Sources/Features/Markdown/MarkdownDocumentRenderer.swift` | typeSettingsEnabled, typeSettingsEnabled, orderedNumber, chatGroup, chatGroup, ... |
| `Sources/Features/Markdown/MarkdownKeyboardAccessoryBar.swift` | divider, view, MarkdownKeyboardAccessoryHost.<init>, MarkdownKeyboardAccessoryHost, active, ... |
| `Sources/Features/Missions/MissionControlScreen.swift` | run, mission, board, roleModels, prompt, ... |
| `Sources/Features/Overview/OverviewScreen.swift` | routinesActiveText, client, loadRowValues, projected, busyRoles, ... |
| `Sources/Features/Projects/KnowledgeDatasetPicker.swift` | isCreating, apiClient, errorMessage, createDataset, selectedName, ... |
| `Sources/Features/Projects/ProjectNotesSection.swift` | subtreeNotes, folder, folderSection, all, updated, ... |
| `Sources/Features/Roles/AgentRow.swift` | currentTask, profile, initials, letters, model, ... |
| `Sources/Features/Roles/AgentsScreen.swift` | enabledSection, commonInstructionsEntry, runJobsEntry, AgentsScreen, currentTask, ... |
| `Sources/Features/Roles/ChatStoriesHeader.swift` | actions, ChatSectionsBar, create, ids, sections, ... |
| `Sources/Features/Roles/MemoryScreen.swift` | chip |
| `Sources/Features/Roles/RoleActionGroup.swift` | reduceMotion, thinkingSeconds, steps, parts, items, ... |
| `Sources/Features/Roles/RoleChatDetailsSheet.swift` | slotRow |
| `Sources/Features/Roles/RoleChatListRow.swift` | statusColor, body, contextLabel, unread, time, ... |
| `Sources/Features/Roles/RoleChatRoomScreen.swift` | quickReplyPillStyle, quickReplyRow |
| `Sources/Features/Roles/RoleChatStartView.swift` | starter, onEditCommand, commandCard, member, onCommand, ... |
| `Sources/Features/Roles/RoleChatVoiceBubble.swift` | RoleChatVoiceStyle, own, others |
| `Sources/Features/Roles/RoleChatsScreen.swift` | avatarPhotoButton |
| `Sources/Features/Roles/RoleCoordinationCard.swift` | RoleCoordinationCard, showsDisclosure, stopping, stop, summary, ... |
| `Sources/Features/Roles/RoleEditorSheet.swift` | summary, trimmedPrompt, isTogglingEnabled, prompt, multiline, ... |
| `Sources/Features/Roles/RoleInstructionEditor.swift` | instructionSection |
| `Sources/Features/Roles/RoleLiveTurnView.swift` | meta, RoleLiveDetailSheet, content, ioSection, title, ... |
| `Sources/Features/Roles/RoleRuntimeContextSheet.swift` | errorText, group, context, service, result, ... |
| `Sources/Features/Roles/SkillCatalogScreen.swift` | body, roleTitle, installedSection, sort, isInstalled, ... |
| `Sources/Features/Routines/RoutineFormScreen.swift` | planCaption, model, stages, body, isDescriptionEditorPresented, ... |
| `Sources/Features/Routines/RoutinesScreen.swift` | body, RoutineRow, list, pendingDelete, schedule, ... |
| `Sources/Features/Secretary/SecretaryDraftCard.swift` | card, stepRow |
| `Sources/Features/ServiceNotifications/NotificationsScreen.swift` | incidentsPage, sectionTitle, loadSystemState, summaryRow |
| `Sources/Features/Settings/AppIconPicker.swift` | stepBlocks, classic, glass, foldedFlight, onClose, ... |
| `Sources/Features/Settings/ComposioIntegrationsScreen.swift` | baseline, isOn, ComposioServiceScreen, toolkit, body, ... |
| `Sources/Features/Settings/ContextSourcesScreen.swift` | body, selectedTask, id, window, TaskRef, ... |
| `Sources/Features/Settings/DevicePairingSheet.swift` | dismiss, success, cameraMessage, isSubmitting, DevicePairingSheet.<init>, ... |
| `Sources/Features/Settings/EditProfileScreen.swift` | new, placeholder, login, text, body, ... |
| `Sources/Features/Settings/ExternalAppAccessSection.swift` | ExternalAppAccessDetails, app, scenePhase, ExternalAppAccessSection, showsAccounts, ... |
| `Sources/Features/Settings/FailoverSettingsSection.swift` | viewModel, limitRow, parser, quotaCard, clock, ... |
| `Sources/Features/Settings/FontSettingsScreen.swift` | controlsCard, selectedFace, size, selectedTone, FontSettingsScreen, ... |
| `Sources/Features/Settings/GmailIntegrationCard.swift` | row |
| `Sources/Features/Settings/HintsScreen.swift` | HintsScreen, center, body, row, passed, ... |
| `Sources/Features/Settings/HintsSettingsSection.swift` | progress, center, body, HintsSettingsSection |
| `Sources/Features/Settings/IntegrationsScreen.swift` | appleSection, isFinanceOpen, color, googleCalendarAccordion, IntegrationAccordionCard, ... |
| `Sources/Features/Settings/JevSettingsScreen.swift` | busy, rowDividerInset, body, reset, error, ... |
| `Sources/Features/Settings/JevUsageSection.swift` | scenarios |
| `Sources/Features/Settings/LinearImportScreen.swift` | setAutoImport, projectStore, detail, previewRelation, taskStore, ... |
| `Sources/Features/Settings/MemoryObserverSettingsScreen.swift` | settingsTask, subtitle, body, save, enabled, ... |
| `Sources/Features/Settings/ProviderDetailScreen.swift` | modelsSection, statusSection, openURL, sessionSection, body, ... |
| `Sources/Features/Settings/RemoteMachinesScreen.swift` | подпись, onRemove, MachineRow, body, viewModel, ... |
| `Sources/Features/Settings/RoleChainSheet.swift` | count, body, disabled, onAction, index, ... |
| `Sources/Features/Settings/RoleModelsSection.swift` | providerTitle, row |
| `Sources/Features/Settings/RuntimeProvidersScreen.swift` | modelsSection, roleModels, body, RuntimeProvidersScreen, rowDividerInset, ... |
| `Sources/Features/Settings/RuntimeStatusScreen.swift` | infoRow, statusRow, RuntimeStatusRow, viewModel, body, ... |
| `Sources/Features/Settings/SecretaryVoicePickerScreen.swift` | SecretaryVoicePickerScreen, selected, selectedMode, row, body, ... |
| `Sources/Features/Settings/ServerRestartRow.swift` | subtitle, ServerRestartRow, body, showConfirm, confirmMessage, ... |
| `Sources/Features/Settings/ServerStatusSection.swift` | body, viewModel, valueText, rowDividerInset, loadedRows, ... |
| `Sources/Features/Settings/ServiceAccountsScreen.swift` | viewModel, body, ClientInfoRow, pendingDelete, accountsSection, ... |
| `Sources/Features/Settings/SettingsScreen.swift` | userSettingsExpanded, signOutSection, body, colorScheme, patched, ... |
| `Sources/Features/Settings/SpeechVoiceSection.swift` | providers, load, provider, systemVoices, SpeechVoiceSection, ... |
| `Sources/Features/Settings/SystemControlSection.swift` | rowDividerInset, viewModel, systemBinding, scanTimeFormatter, reviewerDefaultBinding, ... |
| `Sources/Features/Settings/TaskflowMemoryScreen.swift` | isLoading, loadAgents, api, loadItems, TaskflowMemoryScreen, ... |
| `Sources/Features/Settings/VoiceModelsScreen.swift` | base, extractSaveTask, subtitle, value, serverModelLabel, ... |
| `Sources/Features/Settings/VoiceModelsSupport.swift` | pendingCount, enabledKey, key, maxEntries, entriesKey, ... |
| `Sources/Features/Settings/WebhooksScreen.swift` | WebhooksScreen, hooks, testingID, testMessage, deleting, ... |
| `Sources/Features/Tasks/Detail/CollaborationPlanTemplateOptions.swift` | body, CollaborationPlanTemplateOptions, select |
| `Sources/Features/Tasks/Detail/PlanStepSheets.swift` | detailRow, binding |
| `Sources/Features/Tasks/Detail/TaskCodeChangesViews.swift` | lineRow, gapRow |
| `Sources/Features/Tasks/Detail/TaskLiveActivityView.swift` | icon, subtaskID, loaded, refreshState, errorText, ... |
| `Sources/Features/Tasks/Detail/TaskPreparationView.swift` | options, TaskPreparationView, allowsExecution, preparation, isApplying, ... |
| `Sources/Features/Tasks/Fields/SubtaskFormFieldView.swift` | text, onSubmit, body, AddSubtaskRow |
| `Sources/Features/Tasks/QuickAddTaskView.swift` | projectStore, toolsScroll, card, bodyContent, isDescriptionFocused, ... |
| `Sources/Features/Tasks/Support/TaskToast.swift` | body |
| `Sources/Features/Tasks/TaskArchiveScreen.swift` | closedStore, projectRow, historySection, purgeProject, busyID, ... |
| `Sources/Features/Tasks/TaskCardContent.swift` | body, ExistingTaskDueEditor, dueDateBinding, repeatUntil, attachKnowledgeNote, ... |
| `Sources/Features/Tasks/TaskCreateFlow.swift` | taskCreateFlow, body |

## Entry Points

- `Sources/Features/Settings/JevSettingsScreen.swift::JevSettingsScreen.connection`
- `Sources/Features/Settings/LinearImportScreen.swift::LinearImportScreen.previewSection`
- `Sources/Features/Secretary/SecretaryDraftCard.swift::SecretaryDraftCard.card`
- `Sources/Features/Settings/FontSettingsScreen.swift::FontSettingsScreen.sizeRow`
- `Sources/Features/Knowledge/KnowledgeAskSheet.swift::KnowledgeAskSheet.answerSections`

## Connected Communities

- **Features/Roles · frame** (6 cross-edges)
- **Core/Models +10 dirs** (3 cross-edges)
- **Features/Knowledge +2 dirs** (2 cross-edges)
- **Features/Settings +1 dirs · map** (2 cross-edges)
- **Features/Settings +3 dirs** (2 cross-edges)
- **Core/Models +2 dirs · ComposioToolkit** (2 cross-edges)
- **Core/Networking +11 dirs** (1 cross-edges)
- **Features/Roles +4 dirs · RoleChatsScreen** (1 cross-edges)
- **Features/Coordination +1 dirs · CoordinationBoard** (1 cross-edges)
- **Core/Models +2 dirs · numbersSection** (1 cross-edges)
- **Features/Markdown · blocks** (1 cross-edges)
- **Tests +11 dirs** (1 cross-edges)
- **Core/Models +3 dirs · MissionAssertionStatus** (1 cross-edges)
- **Chat/Composer +4 dirs** (1 cross-edges)
- **Features/Knowledge +7 dirs** (1 cross-edges)
- **Features/Roles · RoleChatDetailsSheet** (1 cross-edges)
- **Features/Settings · RoleModelsViewModel** (1 cross-edges)
- **Features/Settings · date** (1 cross-edges)
- **Features/Knowledge +4 dirs** (1 cross-edges)
- **Features/Coordination +1 dirs · CoordinationStageSheet** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-312")
explore(operation:"context", task:"understand Features/Settings +29 dirs", format:"gcx")
relations(operation:"usages", target:{symbol:"Sources/Features/Settings/JevSettingsScreen.swift::JevSettingsScreen.connection"}, format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
