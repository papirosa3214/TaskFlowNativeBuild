#!/usr/bin/env python3
"""Execute the production Swift validators on macOS, without an iOS Simulator."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

def method(source, marker):
    start = source.index(marker)
    brace = source.index("{", start)
    depth = 1
    end = brace + 1
    while depth:
        if source[end] == "{": depth += 1
        elif source[end] == "}": depth -= 1
        end += 1
    return source[start:end]

def execute(name, function, checks):
    with tempfile.TemporaryDirectory(prefix="taskflow-panel-test-") as folder:
        src=Path(folder)/"main.swift"
        src.write_text("import Foundation\nenum Production {\n"+function+"\n}\n"+checks)
        binary=Path(folder)/"test"
        subprocess.run(["swiftc",str(src),"-o",str(binary)],check=True,capture_output=True,text=True)
        result=subprocess.run([str(binary)],capture_output=True,text=True)
        assert result.returncode==0, name+": production behavior failed"
        print("PASS",name)

source=(ROOT/"Sources/Chat/Output/PanelCommandBridge.swift").read_text()
execute("panel label",method(source,"static func validated"),r'''
func label(_ body: Any) -> String? {
    guard let parsed = Production.validated(body) else { return nil }
    return Mirror(reflecting: parsed).children.first(where: { $0.label == "label" })?.value as? String
}
precondition(label(["id":"1","command":"echo ok","label":"  Проверить связь  "]) == "Проверить связь")
precondition(label(["id":"1","command":"echo ok","label":""]) == nil)
precondition(label(["id":"1","command":"echo ok","label":String(repeating:"x",count:301)]) == nil)
precondition(Production.validated(["id":"1","command":" ","label":"Описание"]) == nil)
''')
source=(ROOT/"Sources/Chat/Output/ChatHTMLView.swift").read_text()
execute("flat HTML marker",method(source,"static func isFlat"),r'''
precondition(Production.isFlat("<!--tf-flat--><p>Пример</p>"))
precondition(Production.isFlat("<!--TF-FLAT-->"))
precondition(!Production.isFlat("<p>Обычный HTML</p>"))
''')

# These wiring assertions intentionally cover both renderer branches, not just
# the standalone HTML block. A missing argument silently defaults to false.
source = (ROOT / "Sources/Features/ChatV1/ChatV1MessageRow.swift").read_text()
block = method(source, "private struct ChatV1BlockView")
text_block = method(source, "private struct ChatV1TextBlockView")
import re
assert re.search(r"ChatV1BlockView\(.*?allowsCommands:\s*allowsCommands\s*&&\s*message\.role\s*==\s*\.assistant\s*&&\s*!isOwnMessage", source, re.S), "Only a role reply may receive the owner's command permission"
assert re.search(r"ChatV1TextBlockView\(.*?allowsCommands:\s*allowsCommands", block, re.S), "Text blocks must receive the checked permission"
assert "let allowsCommands: Bool" in text_block, "Require a permission value rather than silently defaulting"
markdown_calls = re.findall(r"RoleReplyMarkdown\((.*?)\)", text_block, re.S)
assert len(markdown_calls) == 2, "Prepared and historical Markdown branches must be covered"
assert all(re.search(r"allowsCommands:\s*allowsCommands", call) for call in markdown_calls), "Both Markdown paths must forward permission"
assert "ChatHTMLView(html: html, allowsCommands: allowsCommands)" in block
markdown = (ROOT / "Sources/Chat/Output/RoleReplyMarkdown.swift").read_text()
assert "ChatHTMLView(html: html, allowsCommands: allowsCommands && fade == nil)" in markdown
assert "ChatStructuredOutputView(json: json, checklist: checklist, allowsCommands: allowsCommands && fade == nil" in markdown
print("PASS panel permission wiring: role reply, standalone HTML, both Markdown paths")

# Source comes from saved message metadata, is captured in native request, not JS.
api=(ROOT/"Sources/Core/Networking/APIClient+OwnerCommand.swift").read_text()
bridge=(ROOT/"Sources/Chat/Output/PanelCommandBridge.swift").read_text()
html=(ROOT/"Sources/Chat/Output/ChatHTMLView.swift").read_text()
assert 'case chatID = "chat_id"' in api and 'case messageID = "message_id"' in api
assert 'source: request.source' in bridge and 'source: source)' in bridge
assert 'source: source)' in html and 'commandSource: commandSource' in html
assert 'OwnerCommandSource(chatID: message.conversationID, messageID: message.messageID)' in source
assert 'allowsCommands: allowsCommands && saved != nil' in source
print("PASS native saved-message source binding")
