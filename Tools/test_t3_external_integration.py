#!/usr/bin/env python3
"""Native model-contract smoke checks; no phone/simulator or provider invocation."""
from pathlib import Path
import tempfile
import subprocess

root = Path(__file__).resolve().parents[1]
source = root / "Sources/Core/Models/T3ExternalModels.swift"
swift = r'''
import Foundation
func decode<T:Decodable>(_ type:T.Type, _ json:String) -> T {
    try! JSONDecoder().decode(type, from:Data(json.utf8))
}
let hostA = decode(T3Host.self, #"{"id":"a","label":"MacBook"}"#)
let hostB = decode(T3Host.self, #"{"id":"b","label":"Linux-ВМ"}"#)
let providerA = decode(T3Provider.self, #"{"instanceId":"pi","driver":"pi","displayName":"Pi","enabled":true,"installed":true,"models":[{"slug":"local-model","name":"Local model","isDefault":true}]}"#)
let providerB = decode(T3Provider.self, #"{"instanceId":"pi-custom","driver":"pi","displayName":"Pi VM","enabled":true,"installed":true,"models":[{"slug":"local-model","name":"Local model"}]}"#)
let failed = decode(T3Provider.self, #"{"instanceId":"codex","driver":"codex","displayName":"Codex","enabled":true,"installed":true,"status":"error","models":[{"slug":"model","name":"Model"}]}"#)
let unavailable = decode(T3Provider.self, #"{"instanceId":"pi","driver":"pi","displayName":"Pi","enabled":true,"installed":true,"status":"ready","availability":"unavailable","models":[{"slug":"model","name":"Model"}]}"#)
let warning = decode(T3Provider.self, #"{"instanceId":"anti","driver":"antigravity","displayName":"Antigravity","enabled":true,"installed":true,"status":"warning","availability":"available","models":[{"slug":"model","name":"Model"}]}"#)
precondition(!failed.acceptsLaunch && !unavailable.acceptsLaunch && warning.acceptsLaunch && providerA.acceptsLaunch)
let shellA = decode(T3Shell.self, #"{"snapshotSequence":7,"threads":[{"id":"same","projectId":"p","title":"Mac chat","providerInstanceId":"pi","status":"completed","updatedAt":"2026-12-27T09:00:00Z"}],"projects":[{"id":"p","title":"Project","workspaceRoot":"/repo"}],"archivedThreads":[]}"#)
let shellB = decode(T3Shell.self, #"{"snapshotSequence":8,"threads":[{"id":"same","projectId":"p","title":"VM chat","providerInstanceId":"pi-custom","status":"running","updatedAt":"2026-12-27T09:10:00Z"}],"projects":[{"id":"p","title":"Project","workspaceRoot":"/vm"}],"archivedThreads":[]}"#)
let groups = T3Catalog.groups([T3HostCatalog(host:hostA,providers:[providerA],shell:shellA), T3HostCatalog(host:hostB,providers:[providerB],shell:shellB)])
precondition(groups.count == 1 && groups[0].driver == "pi")
precondition(groups[0].threads.count == 2 && Set(groups[0].threads.map(\.key)).count == 2)
precondition(groups[0].threads.first?.key.hostID == "b" && groups[0].working)
// A list refresh recovers a created thread even without a stream delivery;
// an older response must not erase the new row.
let createdShell = decode(T3Shell.self, #"{"snapshotSequence":9,"threads":[{"id":"created","projectId":"p","title":"New chat","providerInstanceId":"pi","status":"running","updatedAt":"2026-12-28T12:00:00Z"}],"projects":[],"archivedThreads":[]}"#)
var refreshed = T3HostCatalog(host:hostA,providers:[providerA],shell:shellA)
refreshed.replaceShellIfCurrent(createdShell)
precondition(T3Catalog.groups([refreshed])[0].threads.map(\.key.threadID) == ["created"])
refreshed.replaceShellIfCurrent(shellA)
precondition(refreshed.cursor == 9 && T3Catalog.groups([refreshed])[0].threads.map(\.key.threadID) == ["created"])
// Native T3 sends repository-identity enrichment as a partial snapshot with empty thread arrays.
// This must neither delete rows nor skip pending thread deltas during replay.
var resumeCatalog = T3HostCatalog(host:hostA,providers:[providerA],shell:shellA)
let enrichment = decode(T3ShellStreamRecord.self, #"{"kind":"snapshot","resolvedRepositoryIdentityRoots":["/repo"],"snapshot":{"snapshotSequence":10,"threads":[],"archivedThreads":[],"projects":[{"id":"p","title":"Project","workspaceRoot":"/repo"}]}}"#)
precondition(resumeCatalog.apply(enrichment), "T3 enrichment is recognized")
precondition(resumeCatalog.cursor == 7 && resumeCatalog.shell?.threads.map(\.id) == ["same"], "enrichment must not erase threads or advance cursor")
let createdDelta = decode(T3ShellStreamRecord.self, #"{"kind":"thread.updated","sequence":8,"location":"active","thread":{"id":"created","projectId":"p","title":"New chat","providerInstanceId":"pi","status":"running","updatedAt":"2026-12-28T12:00:00Z"}}"#)
precondition(resumeCatalog.apply(createdDelta))
precondition(resumeCatalog.cursor == 8 && Set(resumeCatalog.shell!.threads.map(\.id)) == ["same", "created"], "replay after enrichment must preserve new and existing threads")
let emptyEnrichment = decode(T3ShellStreamRecord.self, #"{"kind":"snapshot","resolvedRepositoryIdentityRoots":[],"snapshot":{"snapshotSequence":11,"threads":[],"archivedThreads":[],"projects":[]}}"#)
precondition(resumeCatalog.apply(emptyEnrichment) && resumeCatalog.cursor == 8 && resumeCatalog.shell!.threads.count == 2)
let fullEmpty = decode(T3ShellStreamRecord.self, #"{"kind":"snapshot","snapshot":{"snapshotSequence":12,"threads":[],"archivedThreads":[],"projects":[]}}"#)
precondition(resumeCatalog.apply(fullEmpty) && resumeCatalog.cursor == 12 && resumeCatalog.shell!.threads.isEmpty, "authoritative empty snapshot still removes rows")



precondition(T3Catalog.sameDriver("pi-acp", "pi"))
precondition(T3Catalog.sameDriver("claude_code", "claudeAgent"))
precondition(T3Catalog.driverIconAsset("Claude-Code") == "T3DriverClaude")
precondition(T3Catalog.driverIconAsset("Pi") == "T3DriverPi")
precondition(T3Catalog.driverIconAsset("opencode") == "T3DriverOpenCode")
precondition(T3Catalog.driverIconAsset("codex") == "T3DriverCodex")
precondition(T3Catalog.driverIconAsset("antigravity") == "T3DriverAntigravity")
precondition(T3Catalog.driverIconAsset("unresolved:pi") == nil)
precondition(T3Catalog.driverIconAsset("unknown-driver") == nil)
let aliasProvider = decode(T3Provider.self, #"{"instanceId":"pi-custom","driver":"pi-acp","displayName":"Pi VM","enabled":true,"installed":true,"models":[{"slug":"local-model","name":"Local model"}]}"#)
let aliasGroups = T3Catalog.groups([T3HostCatalog(host:hostA,providers:[providerA],shell:shellA), T3HostCatalog(host:hostB,providers:[aliasProvider],shell:shellB)])
precondition(aliasGroups.count == 1 && aliasGroups[0].threads.count == 2)
let unresolvedGroups = T3Catalog.groups([T3HostCatalog(host:hostA,providers:[],shell:shellA)])
precondition(unresolvedGroups.first?.driver == "unresolved:pi")
precondition(T3Catalog.hostStatus(T3HostCatalog(host:hostA,providers:[providerA],shell:shellA),driver:"pi") == .ready)
precondition(T3Catalog.hostStatus(T3HostCatalog(host:hostA,providers:[providerA],shell:shellA,error:"offline"),driver:"pi") == .offline)
precondition(T3Catalog.hostStatus(T3HostCatalog(host:hostA,providers:[providerA],shell:nil),driver:"pi") == .loading)
precondition(T3Catalog.hostStatus(T3HostCatalog(host:hostA,providers:[unavailable],shell:shellA),driver:"pi") == .unavailable)
precondition(T3Catalog.launchProviders(T3HostCatalog(host:hostB,providers:[aliasProvider],shell:shellB),driver:"pi").count == 1)

let snapshot = decode(T3ThreadSnapshot.self, #"{"snapshotSequence":10,"approvalFingerprints":{"req":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"historyCursor":"opaque","hasMoreHistory":true,"projection":{"thread":{"id":"same","title":"Thread","providerInstanceId":"pi","worktreePath":"/repo"},"runs":[{"id":"run","status":"waiting","ordinal":1}],"runtimeRequests":[{"id":"req","kind":"command","status":"pending","responseCapability":{"type":"live"},"createdAt":"2026-12-27T09:00:00Z"}],"messages":[{"id":"m","role":"assistant","text":"old","streaming":true,"updatedAt":"2026-12-27T09:00:00Z"}],"turnItems":[{"id":"i","threadId":"same","type":"assistant_message","messageId":"m","text":"old","streaming":true,"ordinal":1}],"visibleTurnItems":[{"position":1,"visibility":"local","sourceThreadId":"same","sourceItemId":"i","item":{"id":"i","threadId":"same","type":"assistant_message","messageId":"m","text":"old","streaming":true,"ordinal":1}},{"position":2,"visibility":"local","sourceThreadId":"same","sourceItemId":"approval","item":{"id":"approval","threadId":"same","type":"approval_request","requestId":"req","prompt":"cat file","reason":"read","options":[{"decision":"accept","label":"Allow"},{"decision":"acceptAlways","label":"Always"},{"decision":"decline","label":"Deny"}]}}]}}"#)
var state = T3ThreadState(key:T3ThreadKey(hostID:"a",threadID:"same"))
precondition(state.replace(snapshot))
precondition(state.cursor == 10 && state.rows.count == 2 && state.activeRun?.id == "run")
let approval = state.approvals.first!
precondition(approval.key.hostID == "a" && approval.key.threadID == "same" && approval.request.id == "req")
precondition(approval.choices.map(\.decision) == ["accept","decline"])
let inboxApproval = decode(T3PendingApproval.self, #"{"hostId":"a","threadId":"same","requestId":"req","request":{"id":"req","kind":"command","status":"pending","responseCapability":{"type":"live"},"createdAt":"2026-12-27T09:00:00Z"},"item":{"id":"approval","threadId":"same","type":"approval_request","requestId":"req","prompt":"cat file"},"fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","decisions":["decline"]}"#)
precondition(inboxApproval.choices.map(\.decision) == ["decline"])
let reasonOnly = decode(T3PendingApproval.self, #"{"hostId":"a","threadId":"same","requestId":"req","request":{"id":"req","kind":"command","status":"pending","responseCapability":{"type":"live"},"createdAt":"2026-12-27T09:00:00Z"},"item":{"id":"approval","threadId":"same","type":"approval_request","requestId":"req","reason":"read file"},"fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}"#)
precondition(!reasonOnly.choices.contains(where: {$0.decision == "accept"}))
var changed = state
let changedApproval = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":11,"event":{"threadId":"same","type":"turn-item.updated","payload":{"id":"approval","threadId":"same","type":"approval_request","requestId":"req","prompt":"changed operation","options":[{"decision":"accept","label":"Allow"}]}}}"#)
changed.apply(changedApproval)
precondition(changed.approvals.first?.fingerprint == nil && changed.approvals.first?.choices.isEmpty == true)
precondition(state.approvals.first?.fingerprint == String(repeating:"a",count:64))
let event = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":11,"event":{"threadId":"same","type":"message.updated","payload":{"id":"m","role":"assistant","text":"new","streaming":true,"updatedAt":"2026-12-27T09:01:00Z"}}}"#)
state.apply(event); state.apply(event)
precondition(state.cursor == 11 && state.rows.count == 2 && state.text(for:state.rows[0].item) == "new")
let wrong = decode(T3ThreadSnapshot.self, #"{"snapshotSequence":99,"projection":{"thread":{"id":"other","title":"Other","providerInstanceId":"pi"},"runs":[],"runtimeRequests":[],"messages":[],"turnItems":[],"visibleTurnItems":[]}}"#)
precondition(!state.replace(wrong) && state.cursor == 11)
let resolve = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":12,"event":{"threadId":"same","type":"runtime-request.updated","payload":{"id":"req","kind":"command","status":"resolved","responseCapability":{"type":"live"},"createdAt":"2026-12-27T09:00:00Z"}}}"#)
state.apply(resolve)
precondition(state.approvals.isEmpty)
let history = decode(T3HistoryPage.self, #"{"snapshotSequence":12,"nextCursor":null,"hasMoreHistory":false,"items":[{"position":0,"visibility":"local","sourceThreadId":"same","sourceItemId":"earlier","item":{"id":"earlier","threadId":"same","type":"user_message","messageId":"old","text":"previous","ordinal":0}}]}"#)
state.prepend(history, requestedCursor:"opaque")
state.prepend(history, requestedCursor:"opaque")
precondition(state.rows.count == 3 && state.rows[0].sourceItemId == "earlier")
let unknown = decode(T3ThreadStreamRecord.self, #"{"kind":"cursor","sequence":15}"#)
state.apply(unknown)
precondition(state.cursor == 15)
let stale = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":11,"event":{"threadId":"same","type":"message.updated","payload":{"id":"m","role":"assistant","text":"stale","streaming":false,"updatedAt":"2026-12-27T08:00:00Z"}}}"#)
state.apply(stale)
precondition(state.text(for:state.rows[1].item) == "new")
precondition(T3Route.path(["hosts", "a", "threads", "id/with%sign"]) == "/t3/hosts/a/threads/id%2Fwith%25sign")
precondition(T3Route.path(["hosts", ".."]) == nil)
let foreign = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":16,"event":{"threadId":"other","type":"runtime-request.updated","payload":{"id":"foreign","kind":"command","status":"pending","responseCapability":{"type":"live"},"createdAt":"2026-12-27T09:00:00Z"}}}"#)
state.apply(foreign)
precondition(state.cursor == 15 && state.approvals.isEmpty)
let dynamic = decode(T3TurnItem.self, #"{"id":"dyn","threadId":"same","type":"dynamic_tool","input":{"command":"read"},"output":{"ok":true}}"#)
precondition(dynamic.input == nil && dynamic.output == nil)
var out = T3CommandOutput()
precondition(!out.apply(decode(T3CommandOutputFrame.self, #"{"kind":"replace","text":"one","truncated":false,"running":true}"#)))
precondition(out.apply(decode(T3CommandOutputFrame.self, #"{"kind":"append","text":" two","truncated":true,"running":false}"#)))
precondition(out.text == "one two" && out.truncated)
// Ответ запуска несёт проекцию с первым сообщением — первый ход виден сразу.
let launchJSON = #"{"hostId":"a","threadId":"same","projection":{"thread":{"id":"same","title":"Thread","providerInstanceId":"pi"},"runs":[],"runtimeRequests":[],"messages":[{"id":"m1","role":"user","text":"привет","streaming":false,"createdBy":"user","updatedAt":"2026-12-28T09:00:00Z"}],"turnItems":[{"id":"i1","threadId":"same","type":"user_message","messageId":"m1","text":"привет","streaming":false,"createdBy":"user","ordinal":0}],"visibleTurnItems":[{"position":0,"visibility":"local","sourceThreadId":"same","sourceItemId":"i1","item":{"id":"i1","threadId":"same","type":"user_message","messageId":"m1","text":"привет","streaming":false,"createdBy":"user","ordinal":0}}]}}"#
let receipt = decode(T3LaunchReceipt.self, launchJSON)
precondition(receipt.hostId == "a" && receipt.threadId == "same")
var seeded = T3ThreadState(key: T3ThreadKey(hostID:"a", threadID:"same"))
seeded.seed(receipt.projection!)
precondition(seeded.rows.count == 1 && seeded.text(for: seeded.rows[0].item) == "привет")
// Курсор остаётся пустым: живой поток всё равно заберёт authoritative снимок.
precondition(seeded.cursor == nil)
let foreignReceipt = decode(T3LaunchReceipt.self, #"{"hostId":"a","threadId":"other","projection":{"thread":{"id":"other","title":"Other","providerInstanceId":"pi"},"runs":[],"runtimeRequests":[],"messages":[],"turnItems":[],"visibleTurnItems":[]}}"#)
var foreignSeed = T3ThreadState(key: T3ThreadKey(hostID:"a", threadID:"same"))
foreignSeed.seed(foreignReceipt.projection!)
precondition(foreignSeed.rows.isEmpty && foreignSeed.thread == nil)
// Ответ без проекции — запуск не должен ломаться.
let bare = decode(T3LaunchReceipt.self, #"{"hostId":"a","threadId":"same"}"#)
precondition(bare.projection == nil)
// A provider switch is a command for the same key; the authoritative event moves
// the existing shell row and preserves native transcript identity.
let configuredThread = decode(T3ThreadSnapshot.self, #"{"snapshotSequence":16,"projection":{"thread":{"id":"same","title":"Thread","providerInstanceId":"pi","modelSelection":{"instanceId":"pi","model":"local-model"},"runtimeMode":"approval-required","interactionMode":"default"},"runs":[],"runtimeRequests":[],"messages":[{"id":"m1","role":"user","text":"context","streaming":false,"updatedAt":"2026-12-29T04:00:00Z"}],"turnItems":[{"id":"i1","threadId":"same","type":"user_message","messageId":"m1","text":"context","ordinal":0}],"visibleTurnItems":[{"position":0,"visibility":"local","sourceThreadId":"same","sourceItemId":"i1","item":{"id":"i1","threadId":"same","type":"user_message","messageId":"m1","text":"context","ordinal":0}}]}}"#)
var switched = T3ThreadState(key:T3ThreadKey(hostID:"a",threadID:"same"))
precondition(switched.replace(configuredThread) && switched.canConfigureSelection)
let input = switched.configureInput(providerInstanceId:"codex", model:"model", requestId:"change")!
precondition(input.expectedProviderInstanceId == "pi" && input.expectedModel == "local-model" && input.requestId == "change")
precondition(input.crossesProvider && !state.canConfigureSelection)
precondition(switched.configureInput(providerInstanceId:"pi", model:"local-model", requestId:"noop") == nil)
let switchEvent = decode(T3ThreadStreamRecord.self, #"{"kind":"event","sequence":17,"event":{"threadId":"same","type":"thread.provider-switched","payload":{"id":"same","title":"Thread","providerInstanceId":"codex","modelSelection":{"instanceId":"codex","model":"model"},"runtimeMode":"approval-required","interactionMode":"default"}}}"#)
switched.apply(switchEvent); switched.apply(switchEvent)
precondition(switched.key.hostID == "a" && switched.key.threadID == "same" && switched.rows.count == 1 && switched.text(for:switched.rows[0].item) == "context")
precondition(switched.thread?.modelSelection?.instanceId == "codex" && switched.thread?.interactionMode == "default")
let switchReceipt = decode(T3ConfigureReceipt.self, #"{"hostId":"a","threadId":"same","status":"confirmed","modelSelection":{"instanceId":"codex","model":"model"}}"#)
precondition(switchReceipt.matches(key:switched.key,input:input))
precondition(!switchReceipt.matches(key:T3ThreadKey(hostID:"b",threadID:"same"),input:input))
let targetProvider = decode(T3Provider.self, #"{"instanceId":"codex","driver":"codex","displayName":"Codex","enabled":true,"installed":true,"models":[{"slug":"model","name":"Model"}]}"#)
var switchCatalog = T3HostCatalog(host:hostA,providers:[providerA,targetProvider],shell:shellA)
let regroup = decode(T3ShellStreamRecord.self, #"{"kind":"thread.updated","sequence":18,"location":"active","thread":{"id":"same","projectId":"p","title":"Mac chat","providerInstanceId":"codex","modelSelection":{"instanceId":"codex","model":"model"},"status":"completed","updatedAt":"2026-12-29T04:00:00Z"}}"#)
precondition(switchCatalog.apply(regroup))
let regrouped = T3Catalog.groups([switchCatalog])
precondition(regrouped.flatMap(\.threads).count == 1 && regrouped.first(where: {$0.driver == "codex"})?.threads.first?.key == switched.key)
print("T3 wire, driver grouping, exact host/thread identity, replay and approval checks passed")
'''
with tempfile.TemporaryDirectory(prefix="taskflow-t3-ios-test-") as directory:
    path = Path(directory)
    (path/"main.swift").write_text(swift)
    subprocess.run(["swiftc",str(source),str(path/"main.swift"),"-o",str(path/"checks")],check=True)
    subprocess.run([str(path/"checks")],check=True)

# Every known brand asset is real and self-contained, no remote URL or guessed icon.
import json
import xml.etree.ElementTree as ET
asset_root = root / "Resources/Assets.xcassets"
for name in ("Codex", "Claude", "Pi", "OpenCode", "Antigravity", "Cursor", "Fx", "ACP", "Kiro", "Muse"):
    asset = asset_root / ("T3Driver" + name + ".imageset")
    contents = json.loads((asset / "Contents.json").read_text())
    for item in contents["images"]:
        path = asset / item["filename"]
        assert path.is_file()
        if path.suffix == ".svg":
            doc = ET.parse(path).getroot()
            assert doc.tag.endswith("svg") and doc.attrib.get("viewBox")
            assert len(doc.findall(".//{http://www.w3.org/2000/svg}path")) > 0
        else:
            assert path.read_bytes().startswith(bytes([137, 80, 78, 71]))
starter = (root / "Sources/Features/ChatV1/T3ExternalAgentScreen.swift").read_text()
new_thread = starter.split("struct T3ExternalNewThreadScreen", 1)[1].split("private struct T3EnvironmentPicker", 1)[0]
assert "t3.newThread.project" in starter and "t3.newThread.machine" in starter
assert ".navigationDestination(isPresented: $showsMachines)" in starter
assert "T3Catalog.launchProviders(host, driver: driver)" in starter
assert "host?.shell?.projects" in starter
assert "providerInstanceId: provider.id, model: model.id" in starter
assert "requestId: UUID().uuidString" in starter and "if let pending, let pendingHost" in starter
assert "projectID = nil" in starter.split("private func selectHost",1)[1].split("private func launch",1)[0]
assert "modelID = nil" in starter.split("private func selectHost",1)[1].split("private func launch",1)[0]
# Первый ход продолжается в том же окне: маршрут не меняется, тред открывается
# на месте стартового экрана, а первое сообщение приходит из ответа запуска.
assert "openRoute" not in new_thread
assert "launched = result" in new_thread
assert "T3ExternalThreadScreen(key: launched.key, seed: launched.projection)" in new_thread
# Согласованный вид стартового экрана не тронут: те же элементы, что и у
# нативного стартера.
assert "Выбрать рабочую папку" in starter and "Выбрать машину" in starter
# Каталог восполняет пропущенные события снимком T3 при открытии списка и запуске.
assert ".task { await catalog.refreshShells() }" in starter, "T3 list never refreshes on return"
assert "await catalog.refreshShells(hostID: selectedHost.id)" in new_thread, "launch does not refresh catalog"
client = (root / "Sources/Core/Networking/T3ExternalClient.swift").read_text()
assert "func refreshShells(hostID: String? = nil) async" in client
assert "hosts[index].replaceShellIfCurrent" in client
# Стартовый экран должен использовать ту же общую геометрию ввода, что и открытый тред.
assert "ChatV1ComposerChrome(focused: composerFocused" in new_thread, "T3 starter bypasses shared composer chrome"
assert "focus: $composerFocused" in new_thread
assert ".padding(.bottom, TFSpacing.xs)" in new_thread
assert "Что будем создавать" in starter
print("T3 launch UI, in-place first turn, host status, canonical provider assets and unknown driver fallback passed")
