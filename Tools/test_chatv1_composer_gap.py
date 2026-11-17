#!/usr/bin/env python3
"""Целевые host-проверки composer v1: wiring + исполнение production Swift."""
from pathlib import Path
import subprocess
import tempfile
import os
import re
import argparse
import unittest

parser = argparse.ArgumentParser()
parser.add_argument('--root')
args, unittest_args = parser.parse_known_args()
ROOT = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]
def read(path):
    p = ROOT / path
    return p.read_text() if p.exists() else ''
SCREEN = read('Sources/Features/ChatV1/ChatV1ChatScreen.swift')
STORE = read('Sources/Core/Store/LocalStore.swift')
ROW = read('Sources/Features/ChatV1/ChatV1MessageRow.swift')

class ComposerGap(unittest.TestCase):
    maxDiff = 300
    def test_reply_wiring(self):
        self.assertIn('chat.replyDraft', SCREEN)
        self.assertIn('ChatOwnerReply.target', ROW)
        self.assertIn('replyToMessageID: pending.replyToMessageID', SCREEN)
        self.assertIn('replyTarget = nil', SCREEN)
    def test_quick_replies_belong_to_row(self):
        self.assertIn('ChatQuickReplyPolicy.replies', ROW)
        self.assertIn('quickReplyRow', ROW)
        self.assertNotIn('quickReplyRow', SCREEN)
    def test_pending_database_transition(self):
        self.assertIn('func completeV1Outgoing(', STORE)
        body = STORE.split('func completeV1Outgoing(', 1)[1].split('///', 1)[0]
        self.assertIn('queue.write', body)
        self.assertIn('commitSavedRow', body)
        self.assertIn('DELETE FROM chat_v1_draft', body)
        self.assertIn('try pending.payload()', SCREEN)
        self.assertLess(SCREEN.index('try pending.payload()'), SCREEN.index('draft = ""', SCREEN.index('private func send()')))
        self.assertIn('pending.failed = true', SCREEN)
        self.assertIn('Повторить', ROW)
    def test_mentions_and_discussion(self):
        self.assertIn('ChatV1ComposerPolicy.mentionQuery', SCREEN)
        self.assertIn('RoleMemberAvatar(member:', SCREEN)
        self.assertNotIn('chat.discussionStatus', SCREEN)
        self.assertNotIn('api.taskDiscussions(taskID:', SCREEN)
        self.assertNotIn('loadDiscussionStatus', SCREEN)
        self.assertNotIn('onStop:', SCREEN.split('ChatVoiceComposer(',1)[1].split('\n            )',1)[0])
    def test_executable_rules(self):
        path = ROOT / 'Sources/Features/ChatV1/ChatV1Outgoing.swift'
        self.assertTrue(path.exists(), 'нет исходящей записи v1')
        # Production Codable/state, настоящие правила ответа и быстрых вариантов.
        files = ['Sources/Core/Models/ChatComposerStyle.swift','Sources/Core/Models/ChatComposerControls.swift','Sources/Core/Models/ChatComposerLayout.swift','Sources/Features/ChatV1/ChatV1ComposerPolicy.swift','Sources/Chat/Composer/ChatOwnerReply.swift','Sources/Core/Models/ChatQuickReplyPolicy.swift','Sources/Features/ChatV1/ChatV1ComposerMessage.swift','Sources/Features/ChatV1/ChatV1Outgoing.swift']
        source = 'import NewChatCore\n' + '\n'.join(read(f) for f in files)
        source += r'''
func check(_ value: @autoclosure () -> Bool, _ message: String) { if !value() { fatalError(message) } }
check(ChatV1ComposerPolicy.mentionQuery(in: "позови @Раз") == "Раз", "mention")
check(ChatV1ComposerPolicy.mentionQuery(in: "a@b") == nil, "email")
check(ChatV1ComposerPolicy.mentionQuery(in: "@Имя ") == nil, "space")
check(ChatV1ComposerPolicy.insertingMention("Разработчик", into: "Привет @Раз") == "Привет @Разработчик ", "insert")
check(ChatOwnerReply.target(id: "q", text: "вопрос", isSessionMarker: false)?.messageID == "q", "reply")
check(ChatOwnerReply.target(id: "q", text: "", isSessionMarker: true) == nil, "marker")
let question = try! JSONDecoder().decode(ChatV1ComposerMessage.self, from: Data(#"{"id":"q","from_user_id":"role","text":"Вопрос","quick_replies":["а","б","в","г"]}"#.utf8))
var pending = ChatV1Outgoing(id: "local-1", chatID: "c", text: "ответ", attachmentIDs: ["file"], mode: "work", executionMode: nil, model: "chosen", replyToMessageID: "q", userID: "owner", userName: "Максим")
let payload = try! pending.payload()
check(ChatMessageV1(json: try! NewChatCore.JSONValue.parse(payload)) != nil, "outgoing must render in real feed")
let owner = try! JSONDecoder().decode(ChatV1ComposerMessage.self, from: payload)
check(ChatQuickReplyPolicy.replies(for: question, in: [question], ownerID: "owner") == ["а","б","в"], "max3")
check(ChatQuickReplyPolicy.replies(for: question, in: [question, owner], ownerID: "owner") == nil, "owner hides")
check(ChatV1Outgoing.decode(payload)?.replyToMessageID == "q", "reply retained")
pending.failed = true
let retry = ChatV1Outgoing.decode(try! pending.payload())!
check(retry.failed && retry.text == "ответ" && retry.attachmentIDs == ["file"] && retry.model == "chosen", "retry loses input")
pending.acceptedPayload = Data("accepted".utf8)
check(ChatV1Outgoing.decode(try! pending.payload())?.acceptedPayload == pending.acceptedPayload, "ack retained")
let saved = Data(#"{"id":"server-1","from_user_id":"owner","text":"ответ","attachments":[{"id":"file"}],"reply_to_message_id":"q"}"#.utf8)
pending.acceptedPayload = nil
pending.failed = false
check(pending.matchesSaved(saved), "socket before ack must remove local copy")
let foreign = Data(#"{"id":"server-2","from_user_id":"other","text":"ответ","attachments":[{"id":"file"}],"reply_to_message_id":"q"}"#.utf8)
check(!pending.matchesSaved(foreign), "other author")
pending.failed = true
check(!pending.matchesSaved(saved), "failed unrelated retry stays")
print("Production rules passed")
'''
        with tempfile.TemporaryDirectory(prefix='tf-composer-gap-') as d:
            p = Path(d); (p/'main.swift').write_text(source)
            core = sorted(str(f) for f in (ROOT/'Packages/NewChatCore/Sources/NewChatCore').glob('*.swift'))
            subprocess.run(['swiftc', '-emit-module', '-emit-library', '-module-name', 'NewChatCore', '-emit-module-path', str(p/'NewChatCore.swiftmodule'), '-o', str(p/'libNewChatCore.dylib'), *core], check=True)
            subprocess.run(['swiftc', '-I', str(p), '-L', str(p), '-lNewChatCore', '-Xlinker', '-rpath', '-Xlinker', str(p), str(p/'main.swift'), '-o', str(p/'run')], check=True)
            subprocess.run([str(p/'run')], check=True)

    def test_real_database_transition(self):
        # Настоящие методы LocalStore, без копии SQL и без живой базы.
        # Повторно используем ранее собранный macOS GRDB; Xcode не запускаем.
        self.assertIn('func completeV1Outgoing(', STORE, 'нет атомарной замены исходящей строки')
        products = Path(os.environ.get('TF_GRDB_HOST_PRODUCTS', '/tmp/grdb-stand-build/out/Products/Debug'))
        self.assertTrue((products/'libGRDB.a').exists(), 'нужен macOS GRDB: TF_GRDB_HOST_PRODUCTS')
        def member(signature):
            start = STORE.index(signature)
            start = STORE.rfind('\n', 0, start) + 1
            match = re.search(r'^    }(?:\(\))?$', STORE[start:], re.M)
            self.assertIsNotNone(match, signature)
            return STORE[start:start + match.end()]
        members = ['struct RawMessageRow:', 'struct DraftRow:', 'struct FeedRow:',
                   'func upsertV1Draft(', 'func upsertMessages(', 'func completeV1Outgoing(',
                   'func commitSaved(', 'func v1FeedNow(', 'private static func commitSavedRow(',
                   'private static func writeV1Draft(', 'private static func fetchDrafts(',
                   'private static func fetchFeedWindow(', 'private static func fetchRawWindow(',
                   'private static func messageElements(', 'private static func array(',
                   'private static func string(', 'private static func int(', 'private static func data(',
                   'private static let draftTimestampFormatter:']
        source = 'import Foundation\nimport GRDB\n' + read('Sources/Features/ChatV1/ChatV1Outgoing.swift')
        source += '\nenum LocalStoreError: Error { case unexpectedPayload }\n'
        source += 'final class LocalStore { let queue: DatabaseQueue; static let v1MessageWindow = 200; init(_ q: DatabaseQueue) { queue = q }\n'
        source += '\n'.join(member(m) for m in members) + '\n}\n'
        schema = read('Sources/Core/Store/LocalDatabase.swift')
        # Только migrator, никакого LocalDatabase.shared и пути пользовательской БД.
        start = schema.index('    private static var migrator:')
        schema = schema[start:schema.rfind('}')].replace('private static var', 'static var')
        source += 'enum Schema {\n' + schema + '\n}\n'
        source += r'''
func check(_ value: @autoclosure () throws -> Bool, _ message: String) rethrows { if try !value() { fatalError(message) } }
let q = try DatabaseQueue()
try Schema.migrator.migrate(q)
let store = LocalStore(q)
var pending = ChatV1Outgoing(id: "local-1", chatID: "c", text: "hello", attachmentIDs: [], mode: "work", executionMode: "chat", model: nil, replyToMessageID: "question", userID: "owner", userName: "Максим")
try store.upsertV1Draft(chatID: "c", messageID: pending.id, payload: pending.payload())
try check(store.v1FeedNow(chatID: "c").map(\.id) == ["local-1"], "immediate local row")
pending.failed = true
try store.upsertV1Draft(chatID: "c", messageID: pending.id, payload: pending.payload())
try check(ChatV1Outgoing.decode(store.v1FeedNow(chatID: "c")[0].payload)?.failed == true, "failure survives")
let saved = Data(#"{"message":{"id":"server-1","sequence":42,"text":"hello","from_user_id":"owner","reply_to_message_id":"question"}}"#.utf8)
try store.completeV1Outgoing(chatID: "c", localID: pending.id, payload: saved, queued: false)
try check(store.v1FeedNow(chatID: "c").map(\.id) == ["server-1"], "no duplicate on ack")
// WebSocket сохраняет строку до HTTP ack — всё равно одна строка.
pending.failed = false
try store.upsertV1Draft(chatID: "c", messageID: pending.id, payload: pending.payload())
try store.commitSaved(chatID: "c", payload: saved)
try check(store.v1FeedNow(chatID: "c").map(\.id) == ["server-1"], "socket before ack")
try store.completeV1Outgoing(chatID: "c", localID: pending.id, payload: saved, queued: false)
try check(store.v1FeedNow(chatID: "c").count == 1, "late ack idempotent")
// queued не становится историей; плохой ack не съедает ввод.
try store.upsertV1Draft(chatID: "c", messageID: pending.id, payload: pending.payload())
do { try store.completeV1Outgoing(chatID: "c", localID: pending.id, payload: Data("{}".utf8), queued: false); fatalError("bad ack accepted") } catch {}
try check(store.v1FeedNow(chatID: "c").count == 2, "rollback preserves draft")
try store.completeV1Outgoing(chatID: "c", localID: pending.id, payload: saved, queued: true)
try check(store.v1FeedNow(chatID: "c").count == 1, "queued only in pill")
print("Real GRDB delivery passed")
'''
        with tempfile.TemporaryDirectory(prefix='tf-gap-db-') as d:
            p = Path(d); (p/'main.swift').write_text(source)
            subprocess.run(['swiftc', '-I', str(products), '-I', os.environ.get('TF_GRDB_SQLITE_MODULE', '/Users/max/Проекты/TaskFlowNativeBuild/build_check/SourcePackages/checkouts/GRDB.swift/Sources/GRDBSQLite'), '-L', str(products), '-lGRDB', '-lsqlite3', str(p/'main.swift'), '-o', str(p/'run')], check=True)
            subprocess.run([str(p/'run')], check=True)

if __name__ == '__main__': unittest.main(argv=['composer-gap', *unittest_args])
