#!/usr/bin/env python3
"""Host-only tests: the real NoteDocument wire model/parser and Mermaid policy."""
from pathlib import Path
import hashlib
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MAIN = r'''
import Foundation

var failed = 0
func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    if condition() { print("ok \(name)") }
    else { failed += 1; print("FAIL \(name)") }
}
let source = "flowchart TD\n  A[Вопрос] --> B[Ответ]"
let markdown = "```mermaid\n\(source)\n```"
let parsed = MarkdownParser.parse(markdown, cached: false, streaming: false)
func route(_ blocks: [NoteBlock], streaming: Bool) -> MermaidRenderPolicy.Disposition? {
    guard blocks.count == 1, case .codeBlock(let language) = blocks[0].kind else { return nil }
    return MermaidRenderPolicy.disposition(language: language, source: blocks[0].plainText, streaming: streaming)
}
check("Markdown fallback fence becomes diagram", route(parsed, streaming: false) == .render)
let document = try NoteDocument.fromServer(.string("""
{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"mermaid"},"content":[{"type":"text","text":"flowchart TD\\nA --> B"}]}]}
"""))
check("prepared note/chat document recognizes codeBlock Mermaid", route(document.blocks, streaming: false) == .render)
check("live stream only shows source, never invokes engine", route(parsed, streaming: true) == .code)
check("unrelated language remains code", MermaidRenderPolicy.disposition(language: "swift", source: source, streaming: false) == .code)
check("language case insensitive", MermaidRenderPolicy.disposition(language: "MERMAID", source: source, streaming: false) == .render)
check("empty rejected", MermaidRenderPolicy.disposition(language: "mermaid", source: " \n", streaming: false) == .rejected)
check("oversize rejected", MermaidRenderPolicy.disposition(language: "mermaid", source: String(repeating: "я", count: 10000), streaming: false) == .rejected)
check("too many lines rejected", MermaidRenderPolicy.disposition(language: "mermaid", source: String(repeating: "A-->B\n", count: 401), streaming: false) == .rejected)
check("legacy config overrides rejected", MermaidRenderPolicy.disposition(language: "mermaid", source: "%%{init: {securityLevel:'loose'}}%%\n" + source, streaming: false) == .rejected)
check("frontmatter overrides rejected", MermaidRenderPolicy.disposition(language: "mermaid", source: "\n---\nconfig:\n  securityLevel: loose\n---\n" + source, streaming: false) == .rejected)
check("normal source unchanged", parsed[0].plainText == source)
check("small geometry", MermaidRenderPolicy.height(width: 320, aspect: 0.5) == 160)
check("minimum geometry", MermaidRenderPolicy.height(width: 320, aspect: 0.1) == 80)
check("maximum geometry", MermaidRenderPolicy.height(width: 320, aspect: 5) == 640)
check("invalid geometry", MermaidRenderPolicy.height(width: 320, aspect: .infinity) == 180)
exit(failed == 0 ? 0 : 1)
'''

with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path / "main.swift").write_text(MAIN)
    binary = path / "run"
    sources = ["Sources/Core/Common/JSONValue.swift", "Sources/Core/Common/LastValueCache.swift", "Sources/Core/Text/MarkdownParseCache.swift", "Sources/Core/Models/NoteDocument.swift", "Sources/Core/Text/MarkdownCodeSyntax.swift", "Sources/Core/Text/MarkdownParser.swift", "Sources/Core/Text/MermaidRenderPolicy.swift"]
    subprocess.run(["swiftc", *[str(ROOT / s) for s in sources], str(path / "main.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

asset = ROOT / "Resources/Mermaid/mermaid.min.js"
assert hashlib.sha256(asset.read_bytes()).hexdigest() == "581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8", "Mermaid 11.17.2 asset changed"
assert "The MIT License" in (asset.parent / "LICENSE").read_text()
print("ok official Mermaid 11.17.2 bundle SHA-256 and license")

# Optional macOS WebKit smoke using the exact shell and official bundled JS.
# Kept separate from the mandatory pure Swift test so the normal CI never
# needs a simulator/WindowServer or an additional app build.
if "--webkit" in sys.argv:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)
        swift = (ROOT / "Sources/Chat/Output/MermaidDiagramView.swift").read_text()
        shell = swift.split('static let shell = """\n', 1)[1].split('    """', 1)[0]
        (path / "shell.html").write_text(shell)
        binary = path / "webkit-smoke"
        subprocess.run(["swiftc", "-parse-as-library", str(ROOT / "Tools/mermaid_webkit_stand.swift"), "-o", str(binary)], check=True)
        subprocess.run([str(binary), str(asset.parent), str(path / "shell.html")], check=True)
