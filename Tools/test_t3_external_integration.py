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
print("T3 wire, driver grouping, exact host/thread identity, replay and approval checks passed")
'''
with tempfile.TemporaryDirectory(prefix="taskflow-t3-ios-test-") as directory:
    path = Path(directory)
    (path/"main.swift").write_text(swift)
    subprocess.run(["swiftc",str(source),str(path/"main.swift"),"-o",str(path/"checks")],check=True)
    subprocess.run([str(path/"checks")],check=True)
