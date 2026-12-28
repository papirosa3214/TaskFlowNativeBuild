#!/usr/bin/env python3
"""Exercise real note document decoding and the createNote HTTP body (mock transport)."""
from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
api = (root/'Sources/Core/Networking/APIClient+Notes.swift').read_text()
create = api[api.index('    func createNote('):api.index('    func patchNote(')]
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp)/'main.swift'
    main.write_text('''import Foundation
final class APIClient {
    enum Method { case post }
    var body: [String: JSONValue] = [:]
    func request(_ method: Method, _ path: String, body: [String: JSONValue]) async throws -> ApiNote {
        precondition(path == "/notes")
        self.body = body
        return ApiNote(id: "new", folderId: nil, content: body["content"], markdown: nil, createdAt: nil, updatedAt: nil)
    }
''' + create + '''}
func check(_ value: Bool, _ label: String) {
    if !value { print("FAIL: " + label); exit(1) }
}
let api = APIClient()
let created = try await api.createNote(folderId: 7, content: .string(""))
check(api.body["folder_id"] == .number(7), "folder retained")
check(api.body["content"]?.stringValue?.isEmpty == false, "POST must contain valid empty document JSON")
let newDoc = try NoteDocument.fromServer(created.content)
check(newDoc.isEffectivelyEmpty && newDoc.blocks.count == 1, "new note opens as empty editable paragraph")
let oldDoc = try NoteDocument.fromServer(.string(""))
check(oldDoc.isEffectivelyEmpty && oldDoc.blocks.count == 1, "old empty note opens")
let valid = #"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Проверка"}]}]}"#
let real = try NoteDocument.fromServer(.string(valid))
check(real.derivedTitle == "Проверка", "nonempty content preserved")
let preserved = try await api.createNote(content: .string(valid))
check(preserved.content == .string(valid), "existing content is not changed")
for bad: JSONValue? in [.string("bad JSON"), .string("{}"), nil] {
    do { _ = try NoteDocument.fromServer(bad); check(false, "malformed data must not be hidden") } catch {}
}
print("PASS: valid blank creation, legacy empty notes, existing text and strict error handling")
''')
    binary = Path(tmp)/'run'
    subprocess.run(['swiftc', str(root/'Sources/Core/Common/JSONValue.swift'), str(root/'Sources/Core/Models/Note.swift'), str(root/'Sources/Core/Models/NoteDocument.swift'), str(main), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

# The destination must observe the actual model in its own SwiftUI body,
# not read it only from the deferred navigationDestination builder.
screen = (root/'Sources/Features/Knowledge/NotesScreen.swift').read_text()
assert '.navigationDestination(isPresented: $opensNotes) {\n            NotesDirectoryPage(viewModel: viewModel' in screen
body = screen.split('private struct NotesDirectoryPage: View {', 1)[1].split('private func knowledgePage', 1)[0]
assert 'let groups = NotesTreeRow.groupRootFolders(viewModel.rows)' in body
assert 'let expanded = viewModel.expandedFolderIDs' in body
assert 'notesPage(rows: groups.regular, expanded: expanded)' in body

# Compile the production tree/cache/toggle and row grouping on the host,
# using only synthetic rows, and observe invalidation without leaving the page.
model = (root/'Sources/Features/Knowledge/NotesViewModel.swift').read_text()
tree = model[model.index('    func toggleExpanded('):model.index('    // MARK: - Создание')]
rowtypes = model[model.index('enum NotesDateOrder:'):]
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp)/'main.swift'
    main.write_text('''import Foundation
import Observation
struct NoteListItem: Equatable {
    let id: String; let title: String; let folderId: Int?
    var createdAt: String? = nil; var updatedAt: String? = nil
}
enum DateFormats { static func sqliteUTC(_ string: String) -> Date? { nil } }
@Observable final class NotesViewModel {
    var folders: [ApiJournalFolder] = []
    var notes: [NoteListItem] = []
    var expandedFolderIDs: Set<Int> = []
    var noteDateOrder = NotesDateOrder.newestFirst
''' + tree + '''}
''' + rowtypes + '''
final class Probe: @unchecked Sendable { var changes = 0 }
let vm = NotesViewModel()
vm.folders = [.init(id: 1,name:"Корень",parentId:nil), .init(id:2,name:"Вложенная",parentId:1), .init(id:3,name:"Пустая",parentId:nil)]
vm.notes = [.init(id:"n",title:"Документ",folderId:2)]
let probe = Probe()
func observe() -> ([String], Set<Int>) {
    withObservationTracking {
        (NotesTreeRow.groupRootFolders(vm.rows).regular.map(\\.id), vm.expandedFolderIDs)
    } onChange: { probe.changes += 1 }
}
precondition(observe().0 == ["f:1","f:3"])
vm.toggleExpanded(1)
precondition(probe.changes == 1, "opening invalidates the displayed tree")
precondition(observe().0 == ["f:1","f:2","f:3"])
vm.toggleExpanded(2)
precondition(probe.changes == 2)
precondition(observe().0 == ["f:1","f:2","n:n","f:3"])
vm.toggleExpanded(3)
precondition(probe.changes == 3 && observe().1.contains(3), "empty folder chevron updates")
vm.toggleExpanded(1)
precondition(probe.changes == 4 && observe().0 == ["f:1","f:3"])
vm.toggleExpanded(1)
precondition(probe.changes == 5 && observe().0 == ["f:1","f:2","n:n","f:3"])
print("PASS: live observation for expand, nested expand, empty chevron, collapse and re-expand")
''')
    binary = Path(tmp)/'run'
    subprocess.run(['swiftc', str(root/'Sources/Core/Common/JSONValue.swift'), str(root/'Sources/Core/Models/Note.swift'), str(main), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

# Exercise the exact editor load function on fixture responses with the real
# reading state: an empty note opens for writing, existing notes for reading.
editor = (root/'Sources/Features/Knowledge/NoteEditorViewModel.swift').read_text()
load = editor[editor.index('    func load() async {'):editor.index('    // MARK: - Автосохранение')]
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp)/'main.swift'
    main.write_text('''import Foundation
final class APIClient: @unchecked Sendable {
    var result: ApiNote
    init(_ result: ApiNote) { self.result = result }
    func journalFolders() async throws -> [ApiJournalFolder] { [] }
    func note(id: String, format: String?) async throws -> ApiNote { result }
}
enum MarkdownEncoder { static func encode(_ blocks: [NoteBlock]) -> String { blocks.map(\\.plainText).joined(separator: "\\n") } }
@MainActor final class NoteEditorViewModel {
    let apiClient: APIClient
    let noteID = "test"
    var document = NoteDocument.empty
    var reading = NoteReadingState()
    var folders: [ApiJournalFolder] = []
    var isLoading = false
    var loadErrorMessage: String?
    init(_ note: ApiNote) { apiClient = APIClient(note) }
''' + load + '''}
@MainActor func test() async {
    func note(_ content: String, _ markdown: String) -> ApiNote { .init(id:"test",folderId:nil,content:.string(content),markdown:markdown,createdAt:nil,updatedAt:nil) }
    let blank = NoteEditorViewModel(note("", ""))
    await blank.load()
    precondition(blank.loadErrorMessage == nil && blank.reading.isEditing && !blank.reading.hasChanges)
    let new = NoteEditorViewModel(note(NoteDocument.empty.encodeToJSONString(), ""))
    await new.load()
    precondition(new.loadErrorMessage == nil && new.reading.isEditing && !new.reading.hasChanges)
    let existing = NoteEditorViewModel(note(#"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Текст"}]}]}"#, "Текст"))
    await existing.load()
    precondition(existing.loadErrorMessage == nil && !existing.reading.isEditing && existing.reading.markdown == "Текст")
    let invalid = NoteEditorViewModel(note("broken", ""))
    await invalid.load()
    precondition(invalid.loadErrorMessage != nil && !invalid.reading.isEditing)
    print("PASS: editor loads legacy/new empty notes for writing, filled notes for reading and preserves real errors")
}
await test()
''')
    binary = Path(tmp)/'run'
    subprocess.run(['swiftc', str(root/'Sources/Core/Common/JSONValue.swift'), str(root/'Sources/Core/Models/Note.swift'), str(root/'Sources/Core/Models/NoteDocument.swift'), str(root/'Sources/Features/Knowledge/NoteReadingState.swift'), str(main), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
