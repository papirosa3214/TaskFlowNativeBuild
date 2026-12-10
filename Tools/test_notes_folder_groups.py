"""Focused host check for root folder grouping using the production row model."""
from pathlib import Path
import tempfile
import subprocess

root = Path(__file__).resolve().parents[1]
folder = (root / "Sources/Core/Models/Note.swift").read_text().split("public struct ApiJournalFolder", 1)[1]
rows = (root / "Sources/Features/Knowledge/NotesViewModel.swift").read_text().split("struct NotesTreeRow", 1)[1]
with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / "main.swift"
    source.write_text(r'''
import Foundation
struct NoteListItem: Equatable { let id: String }
''' + "public struct ApiJournalFolder" + folder + "\nstruct NotesTreeRow" + rows + r'''
func folder(_ id: Int, _ parent: Int? = nil, _ tagged: Bool? = nil) -> NotesTreeRow {
    .init(rowID: "f:\(id)", kind: .folder(.init(id:id,name:"duplicate",parentId:parent,isTaskArtifact:tagged),noteCount:0,latestNote:nil),depth:parent == nil ? 0 : 1,ancestorContinues:[],isLastChild:false)
}
func note(_ id: String, depth: Int) -> NotesTreeRow {
    .init(rowID:id,kind:.note(.init(id:id)),depth:depth,ancestorContinues:[],isLastChild:false)
}
let input = [folder(1,nil,true),note("a",depth:1),folder(2),folder(3,2,true),folder(4,nil,true),note("b",depth:0)]
let groups = NotesTreeRow.groupRootFolders(input)
precondition(groups.regular.map(\.id) == ["f:2","f:3","b"])
precondition(groups.artifacts.map(\.id) == ["f:1","a","f:4"])
precondition(groups.artifactFolderCount == 2)
let cached = try JSONDecoder().decode(ApiJournalFolder.self,from:Data(#"{"id":7,"name":"old"}"#.utf8))
precondition(cached.isTaskArtifact == nil)
print("Folder grouping, subtree preservation and old cache passed")
''')
    binary = Path(tmp) / "test"
    subprocess.run(["swiftc", str(source), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
