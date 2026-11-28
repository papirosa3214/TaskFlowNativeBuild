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
