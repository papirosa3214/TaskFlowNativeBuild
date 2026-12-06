---
name: gortex-tests-14-dirs
description: "Work in the Tests +14 dirs area — 639 symbols across 98 files (80% cohesion)"
---

# Tests +14 dirs

639 symbols | 98 files | 80% cohesion

## When to Use

Use this skill when working on files in:
- `Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift`
- `Sources/Core/Models/AttentionFeed.swift`
- `Sources/Core/Models/ChatExecutionMode.swift`
- `Sources/Core/Models/ExternalAppAccess.swift`
- `Sources/Core/Models/SubtaskWorkPlan.swift`
- `Sources/Core/Networking/APIClient+Coordination.swift`
- `Sources/Core/Networking/APIClient+Jev.swift`
- `Sources/Core/Networking/APIClient+LocalSync.swift`
- `Sources/Core/Networking/APIClient+OwnerControls.swift`
- `Sources/Core/Networking/APIClient+RoleChats.swift`
- `Sources/Core/Networking/APIClient+ServerSettings.swift`
- `Sources/Core/Networking/APIClient+Speech.swift`
- `Sources/Core/Networking/APIClient+Tasks.swift`
- `Sources/Core/Networking/APIClient.swift`
- `Sources/Core/Store/ChatCacheRow.swift`
- `Sources/Core/Store/DraftWriteBatch.swift`
- `Sources/Features/ChatV1/ChatV1MessageAttachmentMetadata.swift`
- `Sources/Features/Knowledge/KnowledgeDatasetScreen.swift`
- `Sources/Features/Roles/MemoryScreen.swift`
- `Sources/Features/Roles/RoleChatRoomScreen.swift`
- `Sources/Features/Settings/SystemControlSection.swift`
- `Sources/Features/Tasks/Fields/AttachmentsFieldView.swift`
- `Sources/Features/Tasks/Support/TaskAttachmentUpload.swift`
- `Tests/AIUsageTests.swift`
- `Tests/AgentComponentTests.swift`
- `Tests/AgentTraceTests.swift`
- `Tests/AttemptLadderModelTests.swift`
- `Tests/AttentionCardContextTests.swift`
- `Tests/AttentionInboxTests.swift`
- `Tests/BranchPlanTests.swift`
- `Tests/ChatCacheRestoreTests.swift`
- `Tests/ChatChecklistSyncTests.swift`
- `Tests/ChatComposerControlsTests.swift`
- `Tests/ChatExecutionModeTests.swift`
- `Tests/ChatServerBlockTests.swift`
- `Tests/ChatSessionPreferencesTests.swift`
- `Tests/ChatSlashCommandCardTests.swift`
- `Tests/ChatV1FeedProjectionTests.swift`
- `Tests/ChatV1HistoryLoadingTests.swift`
- `Tests/ChatWorkPlanServerStateTests.swift`
- `Tests/ChatWorkspaceTests.swift`
- `Tests/ClawhubSkillTests.swift`
- `Tests/ClosedTasksFeedTests.swift`
- `Tests/CollaborationPlanLiveTests.swift`
- `Tests/CollaborationPlanStateTests.swift`
- `Tests/ComposioConnectionsTests.swift`
- `Tests/ComposioConnectorTests.swift`
- `Tests/ContextObservabilityTests.swift`
- `Tests/CoordinationIntegrationTests.swift`
- `Tests/DeviceOpsTests.swift`
- `Tests/JevSettingsTests.swift`
- `Tests/KnowledgeDocumentDestinationTests.swift`
- `Tests/KnowledgeDocumentEditorTests.swift`
- `Tests/LinearSourceProjectTests.swift`
- `Tests/LocalDbSyncTests.swift`
- `Tests/MemoryModelTests.swift`
- `Tests/OwnerCommandTests.swift`
- `Tests/OwnerControlsDecodingTests.swift`
- `Tests/PlanWorkIntervalsPresentationTests.swift`
- `Tests/ProjectCancellationTests.swift`
- `Tests/ProjectTaskSwipeActionTests.swift`
- `Tests/ProjectTopicsTests.swift`
- `Tests/RealtimeEnergyTests.swift`
- `Tests/RealtimeInvalidationCoalescingTests.swift`
- `Tests/RoleChatComposerTests.swift`
- `Tests/RoleChatDiscussionTests.swift`
- `Tests/RoleChatLiveTurnTests.swift`
- `Tests/RoleChatTests.swift`
- `Tests/RoleChatVoiceTests.swift`
- `Tests/RoleComposioTests.swift`
- `Tests/RoleLoadTests.swift`
- `Tests/RoleQuestionTests.swift`
- `Tests/RoleRuntimeContextTests.swift`
- `Tests/RoleSessionListTests.swift`
- `Tests/SecretsAPITests.swift`
- `Tests/ServerSettingsTests.swift`
- `Tests/ServiceTurnMessageTests.swift`
- `Tests/SubtaskWorkPlanTests.swift`
- `Tests/SystemControlViewModelTests.swift`
- `Tests/TaskActivityScopeTests.swift`
- `Tests/TaskArchiveTests.swift`
- `Tests/TaskCreatedStampTests.swift`
- `Tests/TaskExecutionStateTests.swift`
- `Tests/TaskFamilyNavigationTests.swift`
- `Tests/TaskJournalVisibilityTests.swift`
- `Tests/TaskLiveStreamTests.swift`
- `Tests/TaskMergeStateTests.swift`
- `Tests/TaskOutcomeTests.swift`
- `Tests/TaskPreparationReplyTests.swift`
- `Tests/TaskReviewTests.swift`
- `Tests/ToolResultArtifactTests.swift`
- `Tests/WidgetTableTests.swift`
- `Tools/chatv1_feed_window_stand.swift`
- `VoiceMessageLab/App/VoiceMessageLabApp.swift`
- `VoiceMessageLab/Domain/LocalVoiceMessageStore.swift`
- `VoiceMessageLabTests/LocalVoiceMessageStoreTests.swift`
- `VoiceMessageLabTests/VoiceMessageLabModelTests.swift`
- `VoiceMessageLabTests/VoiceRecorderStateTests.swift`

## Key Files

| File | Symbols |
|------|---------|
| `Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift` | encoded, jsonData |
| `Sources/Core/Models/AttentionFeed.swift` | c, nonempty, question, symbol, unreadCount, ... |
| `Sources/Core/Models/ChatExecutionMode.swift` | resolve, summary, ChatExecutionMode, title, symbol, ... |
| `Sources/Core/Models/ExternalAppAccess.swift` | result, ok, Data |
| `Sources/Core/Models/SubtaskWorkPlan.swift` | SubtaskWorkPlanResponse, plan |
| `Sources/Core/Networking/APIClient+Coordination.swift` | ok, result, Result |
| `Sources/Core/Networking/APIClient+Jev.swift` | message, ms, JevConnectionResult, models, ok, ... |
| `Sources/Core/Networking/APIClient+LocalSync.swift` | roleChatsSync, cursor, taskListRaw, data, data, ... |
| `Sources/Core/Networking/APIClient+OwnerControls.swift` | stuckCount, c, activeRuns, OwnerRuntimeStatus |
| `Sources/Core/Networking/APIClient+RoleChats.swift` | unarchiveRoleChatBody |
| `Sources/Core/Networking/APIClient+ServerSettings.swift` | min, storedNumber, max, explanation, label, ... |
| `Sources/Core/Networking/APIClient+Speech.swift` | provider, text, voice, SpeechTTSRequest, speechAudio |
| `Sources/Core/Networking/APIClient+Tasks.swift` | canChangeExecutor, canUsePlan, branchRootTaskId, scheme, TaskExecutionStatus, ... |
| `Sources/Core/Networking/APIClient.swift` | requestRaw |
| `Sources/Core/Store/ChatCacheRow.swift` | data |
| `Sources/Core/Store/DraftWriteBatch.swift` | isEmpty, DraftWriteBatch, messageIDs, drain, payloads, ... |
| `Sources/Features/ChatV1/ChatV1MessageAttachmentMetadata.swift` | attachments, ChatV1MessageAttachmentMetadata, envelope, ChatV1MessageAttachmentMetadata.<init>, isEmpty, ... |
| `Sources/Features/Knowledge/KnowledgeDatasetScreen.swift` | handleFile |
| `Sources/Features/Roles/MemoryScreen.swift` | importFile |
| `Sources/Features/Roles/RoleChatRoomScreen.swift` | sendVoicePreview, handleFileImport, sendVoice, pendingVoiceExecutionModes, uploadPickedPhoto |
| `Sources/Features/Settings/SystemControlSection.swift` | state, kbTriage, isSystemOn, setReviewerDefault, log, ... |
| `Sources/Features/Tasks/Fields/AttachmentsFieldView.swift` | add |
| `Sources/Features/Tasks/Support/TaskAttachmentUpload.swift` | allowed, icon, codeMimeTypes, sizeText, maxSize, ... |
| `Tests/AIUsageTests.swift` | testDayBreakdownDecodesFromServerPayload, testDecodeServerContractWithUnknownCost |
| `Tests/AgentComponentTests.swift` | testDecodesComponent |
| `Tests/AgentTraceTests.swift` | testLiveConversionKeepsServerTimingAndDoesNotInventMissingDates |
| `Tests/AttemptLadderModelTests.swift` | data, task, AttemptLadderModelTests, testTaskDecodesAttemptLadderFromDetailResponse |
| `Tests/AttentionCardContextTests.swift` | testQuestionUsesOriginalAnswerFormAndPlanUsesTask, testOldServerIsUnsupportedRatherThanAnEmptyInbox, testFormattingDoesNotCorruptAServiceName, testDecodesHintFromServer, sections, ... |
| `Tests/AttentionInboxTests.swift` | ticket, testBlockedTicketShowsReasonNotBoilerplate, testAlertTicketShowsWhatHappenedAndLinksCard, testSectionsKnowNewKinds, testAlertWithoutCardHasNoAction, ... |
| `Tests/BranchPlanTests.swift` | plan, BranchPlanTests, testOldStandalonePlanStillDecodes, testBranchGraphKeepsCardAndExecutableSlotIdentitySeparate, data |
| `Tests/ChatCacheRestoreTests.swift` | serverAnswer, model, rows, body, testServerBodyWinsOverTheCache, ... |
| `Tests/ChatChecklistSyncTests.swift` | testMessageWithoutStateDecodesAsEmpty, testMessageDecodesChecklistState |
| `Tests/ChatComposerControlsTests.swift` | commands, ChatComposerControlsTests, context, testMeasuredContextKeepsRawCountsAndShowsUnclampedOverflow, testLegacyModelDoesNotInventProvider, ... |
| `Tests/ChatExecutionModeTests.swift` | testModeFollowsTheTaskBindingOnly, testWireValuesAndTitlesAreUnambiguous, ChatExecutionModeTests |
| `Tests/ChatServerBlockTests.swift` | w, preview, blocks, testNestedFieldsDecodeServerBlocks, pacer, ... |
| `Tests/ChatSessionPreferencesTests.swift` | ChatSessionPreferencesTests, testProviderLevelsAreNotInvented, model, testLegacyCatalogueDoesNotPretendToSupportTurningOff, testServerDefaultIsDistinctFromExplicitOff, ... |
| `Tests/ChatSlashCommandCardTests.swift` | command, testCardFields, json, ChatSlashCommandCardTests, commands, ... |
| `Tests/ChatV1FeedProjectionTests.swift` | testAttachmentMetadataAbsentNullAndEmptyAreEmpty |
| `Tests/ChatV1HistoryLoadingTests.swift` | testNullOptionalFieldsAreAllowed, testBlocksV1WinOverStoredTextAndLegacyBlocks, testMissingBlocksV1IsParseError, testNullBlocksV1IsParseError |
| `Tests/ChatWorkPlanServerStateTests.swift` | message |
| `Tests/ChatWorkspaceTests.swift` | root, state, listing, testDefaultWhenNothingSelected, json, ... |
| `Tests/ClawhubSkillTests.swift` | installed, testSkillCardKeepsMarkdownAndCanonicalUrl, catalog, testCatalogDecodesFromServerResponse, ClawhubSkillTests, ... |
| `Tests/ClosedTasksFeedTests.swift` | testDecodesServerShape |
| `Tests/CollaborationPlanLiveTests.swift` | testDecodesLivePlanWithProposals, testOldServerPlanStillDecodes |
| `Tests/CollaborationPlanStateTests.swift` | startLoading |
| `Tests/ComposioConnectionsTests.swift` | ComposioConnectionsTests, model, data, testDuplicatesAreCollapsedAndSorted, testResolvedStatusWinsAndUnknownOrDisconnectedAreHidden, ... |
| `Tests/ComposioConnectorTests.swift` | testAccountsAreDecodedFromServerAnswer, testAccountWithoutAddressIsDecoded |
| `Tests/ContextObservabilityTests.swift` | ContextObservabilityTests, testFallbackAndAppliedHaveDifferentMeaning, testMissingUsageIsVisibleInsteadOfFreeUsage, json, testSourceFailureAndTruncationAreExplicit, ... |
| `Tests/CoordinationIntegrationTests.swift` | testSkippedStepDoesNotOfferRestart, testServerEnvelopeAndOptionalReadableFields |
| `Tests/DeviceOpsTests.swift` | testParsesDeviceOpCommand, testUnknownDeviceOpIsNotAnEvent |
| `Tests/JevSettingsTests.swift` | testConnectionResultDecodesBothServerOutcomes |
| `Tests/KnowledgeDocumentDestinationTests.swift` | testSearchChunksWithSameFileNameKeepDatasetIdentity |
| `Tests/KnowledgeDocumentEditorTests.swift` | testOlderServerIsReadOnly |
| `Tests/LinearSourceProjectTests.swift` | testProjectListDecodes |
| `Tests/LocalDbSyncTests.swift` | testChatsSurviveRoundTripThroughTheDatabase, testTasksAreReadInTheServerOrder, restored, oldBody, v1Body, ... |
| `Tests/MemoryModelTests.swift` | MemoryModelTests, memory, testDecodesRoleWrittenMemory, testFileMemoryWithChunks, json |
| `Tests/OwnerCommandTests.swift` | json, OwnerCommandTests, status, startLoading, testTimeoutKeepsOutputAndConfirmedCommandBody, ... |
| `Tests/OwnerControlsDecodingTests.swift` | status, testRuntimeStatusCountsStuckSteps, ack, OwnerControlsDecodingTests, testRuntimeStatusWithoutStuckKeyIsZero, ... |
| `Tests/PlanWorkIntervalsPresentationTests.swift` | testExecutorDTOReadsCurrentReturnAndKeepsOldResponseCompatible |
| `Tests/ProjectCancellationTests.swift` | startLoading |
| `Tests/ProjectTaskSwipeActionTests.swift` | testReadyTaskKeepsCompleteActions |
| `Tests/ProjectTopicsTests.swift` | ProjectTopicsTests, testLegacyChatStillDecodes, testTaskTopicRetainsGroupAndTaskIdentity, chat |
| `Tests/RealtimeEnergyTests.swift` | testTaskInvalidationIsRecognizedWithoutFullTaskPayload, testWrappedServerTaskEventDecodes |
| `Tests/RealtimeInvalidationCoalescingTests.swift` | testПачкаСобытийЗадачиДаётОднуИнвалидацию, RealtimeInvalidationCoalescingTests, task, client, testРевизияЗадачиРастётСразу |
| `Tests/RoleChatComposerTests.swift` | testDeepResearchRequiresResearcherAndKeepsBackwardCompatibility |
| `Tests/RoleChatDiscussionTests.swift` | testDecodesServerSnapshot, decode, testAwaitingDeliveryIsVisible, RoleChatDiscussionTests, discussion, ... |
| `Tests/RoleChatLiveTurnTests.swift` | testMessageDecodesSavedSteps, testSavedThinkingHasDuration, testMessageWithoutStepsStillDecodes |
| `Tests/RoleChatTests.swift` | decode |
| `Tests/RoleChatVoiceTests.swift` | testAudioAttachmentAndTaskBindingDecode |
| `Tests/RoleComposioTests.swift` | testConnectionStatusAndFailureDecode, testWholeCatalogAndEmptySelectionRemainDifferent |
| `Tests/RoleLoadTests.swift` | model, RoleLoadTests, json, testAllRolesAndUnassignedSlotsRemainVisible |
| `Tests/RoleQuestionTests.swift` | a, testPlainMessageKeepsText, camel, testMessageDecodesQuestionWithOptionsAndDescription, message, ... |
| `Tests/RoleRuntimeContextTests.swift` | testDecodesServerLayersAndKeepsUnknownLayerVisible |
| `Tests/RoleSessionListTests.swift` | testContextUsageDecodesAndFormatsPercent |
| `Tests/SecretsAPITests.swift` | testDecodesListWithoutValues |
| `Tests/ServerSettingsTests.swift` | seconds, s, testIntegerCountsDoNotAcceptFraction, minutes, n, ... |
| `Tests/ServiceTurnMessageTests.swift` | ServiceTurnMessageTests, json, testNormalReplyHasNoMarker, testNullMarkerIsNil, message, ... |
| `Tests/SubtaskWorkPlanTests.swift` | SubtaskWorkPlanTests, plan, testExecutorStatesAndProgress, response |
| `Tests/SystemControlViewModelTests.swift` | startLoading, response, configuration, canonicalRequest, tearDown, ... |
| `Tests/TaskActivityScopeTests.swift` | testParallelSlotsNeverUseSharedTotal, data, activity, TaskActivityScopeTests, testLegacyServerDoesNotPresentTaskTotalAsExecutorTotal |
| `Tests/TaskArchiveTests.swift` | refused, active, testProjectPurgeIsAvailableOnlyAfterLoadingArchive, requests, testRealtimeArchiveAndRestoreMoveLists, ... |
| `Tests/TaskCreatedStampTests.swift` | testApiTaskCarriesCreatedAtForStamp |
| `Tests/TaskExecutionStateTests.swift` | testQueueResponseLocksConflictingActions, TaskExecutionStateTests, testFailurePreservesReasonAndRetry, json, state |
| `Tests/TaskFamilyNavigationTests.swift` | canInit, cards, patches, model, buffer, ... |
| `Tests/TaskJournalVisibilityTests.swift` | testJournalKeepsCommentsEvenWhenTextMentionsServiceEvents |
| `Tests/TaskLiveStreamTests.swift` | testRealtimeStreamKeepsTaskSlotAndRunIdentity, TaskLiveStreamTests, testCompletedStreamKeepsTextInsteadOfDisappearing, live, json |
| `Tests/TaskMergeStateTests.swift` | testРазбираетФормуОтветаСервера |
| `Tests/TaskOutcomeTests.swift` | testStandaloneOutcomeContentRemainsVisible, testSubtaskResultsAloneDoNotShowOutcomeSection, testEmptyOutcomeHidesSection |
| `Tests/TaskPreparationReplyTests.swift` | startLoading, startLoading |
| `Tests/TaskReviewTests.swift` | canonicalRequest, handler, startLoading, TaskReviewURLProtocol, requestBody, ... |
| `Tests/ToolResultArtifactTests.swift` | testChunkDecodesSnakeCase, testChunkDecodesLastPageAndMissingTool |
| `Tests/WidgetTableTests.swift` | testFallbackSummaryNamesColumnsAndRows, testFallbackSummaryIsEmptyWithoutAnyData |
| `Tools/chatv1_feed_window_stand.swift` | testUnreadableBodyIsNotAnEmptyPage, testReallyEmptyBodyIsAnEmptyPage |
| `VoiceMessageLab/App/VoiceMessageLabApp.swift` | VoiceMessageLabApp.<init> |
| `VoiceMessageLab/Domain/LocalVoiceMessageStore.swift` | LocalVoiceMessageStore.<init>, LocalVoiceMessageStore, data, indexURL |
| `VoiceMessageLabTests/LocalVoiceMessageStoreTests.swift` | temporaryDirectory, message, LocalVoiceMessageStoreTests, test_saveThenLoad_restoresMessageAndTranscript, tearDownWithError, ... |
| `VoiceMessageLabTests/VoiceMessageLabModelTests.swift` | directory, started, model, transcriber, test_finishRecording_addsAudioBeforeTranscriptCompletes, ... |
| `VoiceMessageLabTests/VoiceRecorderStateTests.swift` | audioURL, directory, VoiceRecorderStateTests, test_cancelRemovesPendingAudioFile |

## Connected Communities

- **Core/Models +10 dirs** (7 cross-edges)
- **Tests · ChatV1HistoryLoadingTests** (6 cross-edges)
- **Tests +11 dirs** (3 cross-edges)
- **Core/Networking +11 dirs** (3 cross-edges)
- **Tests · ChatV1LocalFeedTests** (3 cross-edges)
- **Tests +1 dirs · record** (2 cross-edges)
- **Tests +1 dirs · apply** (2 cross-edges)
- **Features/Roles +5 dirs** (2 cross-edges)
- **Features/Knowledge +2 dirs** (1 cross-edges)
- **Tests · TaskCreatedStampTests** (1 cross-edges)
- **Features/Roles +1 dirs · insertIncoming** (1 cross-edges)
- **Tests +2 dirs · rows** (1 cross-edges)
- **Core/Models +3 dirs · ApiProject** (1 cross-edges)
- **Core/Models +3 dirs · ApiMemory** (1 cross-edges)
- **Core/Models +1 dirs · event** (1 cross-edges)
- **Tests · data** (1 cross-edges)
- **Features/Knowledge +4 dirs** (1 cross-edges)

## How to Explore

```
analyze(operation:"communities", id:"community-477")
explore(operation:"context", task:"understand Tests +14 dirs", format:"gcx")
```

_`format: "gcx"` returns the [GCX1 compact wire format](../../docs/wire-format.md) — round-trippable, ~27% fewer tokens than JSON. Drop it for JSON output; agents using `@gortex/wire` or the Go `github.com/gortexhq/gcx-go` package decode either._
