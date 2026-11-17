#!/usr/bin/env python3
"""Живой ход MarkdownParser: открытый маркер сразу стиль, закрытый — конец стиля.

Готовый текст без второй пары остаётся буквальным. Хост, без симулятора.
Проверяются и общие случаи: тройное выделение, буквальные скобки, ограды
из тильд и inline-код с рядами обратных кавычек.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN = r'''
import Foundation

func dump(_ source: String, streaming: Bool) -> String {
    let blocks = MarkdownParser.parse(source, cached: false, streaming: streaming)
    return blocks.map { block in
        let kind: String
        switch block.kind {
        case .paragraph: kind = "p"
        case .codeBlock: kind = "code"
        default: kind = "other"
        }
        let runs = block.runs.map { run -> String in
            var mark = ""
            if run.bold { mark += "b" }
            if run.italic { mark += "i" }
            if run.strike { mark += "s" }
            if run.code { mark += "c" }
            if run.linkHref != nil { mark += "a" }
            return "[\(mark)]\(run.text)"
        }.joined(separator: "|")
        return "\(kind):\(runs)"
    }.joined(separator: "\n")
}

var failures = 0

func fail(_ message: String) {
    fputs(message, stderr)
    failures += 1
}

func check(_ name: String, _ source: String, streaming: Bool, _ want: String) {
    let got = dump(source, streaming: streaming)
    if got != want {
        fail("FAIL \(name)\n want \(want)\n got  \(got)\n")
        return
    }
    print("ok \(name)")
}

check("stream bold tail", "Это **жир", streaming: true, "p:[]Это |[b]жир")
check("stream bold closed", "Это **жир** после", streaming: true, "p:[]Это |[b]жир|[] после")
check("finished open stays plain", "Это **жир", streaming: false, "p:[]Это **жир")
check("stream strike", "до ~~зач", streaming: true, "p:[]до |[s]зач")
check("stream code", "до `код", streaming: true, "p:[]до |[c]код")
check("stream link", "до [текст", streaming: true, "p:[]до |[a]текст")
check("not italic space", "a * b", streaming: true, "p:[]a * b")
check("stream fence", "```swift\nlet x = 1", streaming: true, "code:[]let x = 1")
check("finished fence raw", "```swift\nlet x = 1", streaming: false, "p:[]```swift\nlet x = 1")

// Тройное выделение: готовый текст совпадает с живым, сырых звёзд нет.
check("triple closed final", "***очень важно***", streaming: false, "p:[bi]очень важно")
check("triple closed live", "***очень важно***", streaming: true, "p:[bi]очень важно")
check("triple open live", "***важ", streaming: true, "p:[bi]важ")

// Незавершённые вложенные маркеры могут менять стиль, но не съедать буквы.
func checkLetters(_ name: String, _ source: String, streaming: Bool) {
    let visible = MarkdownParser.parse(source, cached: false, streaming: streaming)
        .flatMap(\.runs).map(\.text).joined()
    let letters = { (text: String) in String(text.filter { $0.isLetter || $0.isNumber }) }
    guard letters(visible) == letters(source) else {
        fail("FAIL \(name)\n want letters \(letters(source))\n got  \(letters(visible))\n")
        return
    }
    print("ok \(name)")
}
for streaming in [true, false] {
    checkLetters("nested triple strike letters \(streaming)", "***~~*b**", streaming: streaming)
    checkLetters("nested triple code letters \(streaming)", "***`q`*b**", streaming: streaming)
    checkLetters("nested triple sentence letters \(streaming)", "запусти ***`x`*b** дальше", streaming: streaming)
}

// Закрытые квадратные скобки без адреса буквальны; открытый хвост — живой стиль.
check("closed bracket final", "Смотри [1] ниже", streaming: false, "p:[]Смотри [1] ниже")
check("closed bracket live", "Смотри [1] ниже", streaming: true, "p:[]Смотри [1] ниже")
check("closed note bracket live", "[!NOTE] текст", streaming: true, "p:[][!NOTE] текст")
check("open bracket tail live", "до [текст", streaming: true, "p:[]до |[a]текст")

// Ограды: тильды, длина закрывающего ряда, символ и текст после ряда.
func checkCode(_ name: String, _ source: String, streaming: Bool, lang: String?, text: String) {
    let blocks = MarkdownParser.parse(source, cached: false, streaming: streaming)
    guard blocks.count == 1, case .codeBlock(let gotLang) = blocks[0].kind,
          gotLang == lang, blocks[0].runs.count == 1, blocks[0].runs[0].text == text else {
        fail("FAIL \(name)\n want code(\(lang ?? "-")):\(text)\n got  \(dump(source, streaming: streaming))\n")
        return
    }
    print("ok \(name)")
}

checkCode("tilde fence final", "~~~swift\nlet x = 1\n~~~", streaming: false, lang: "swift", text: "let x = 1")
checkCode("tilde fence live closed", "~~~swift\nlet x = 1\n~~~", streaming: true, lang: "swift", text: "let x = 1")
checkCode("tilde fence open live", "~~~swift\nlet x = 1", streaming: true, lang: "swift", text: "let x = 1")
checkCode("tilde fence longer close", "~~~~\ncode\n~~~~~", streaming: false, lang: nil, text: "code")
checkCode("tilde fence short row inside", "~~~~\ncode\n~~~\nmore\n~~~~", streaming: false, lang: nil, text: "code\n~~~\nmore")
checkCode("tilde fence other char inside", "~~~\ncode\n```\nmore\n~~~", streaming: false, lang: nil, text: "code\n```\nmore")
checkCode("tilde fence text after row", "~~~\ncode\n~~~ x\nmore\n~~~", streaming: false, lang: nil, text: "code\n~~~ x\nmore")
check("tilde open final literal", "~~~swift\nlet x = 1", streaming: false, "p:[]~~~swift\nlet x = 1")
check("double tilde is strike", "~~not~~", streaming: false, "p:[s]not")

// Inline-код: ряд закрытия равной длины, короткие ряды внутри буквальны.
check("double backtick code", "до ``a`b`` после", streaming: false, "p:[]до |[c]a`b|[] после")
check("double backtick code live", "до ``a`b`` после", streaming: true, "p:[]до |[c]a`b|[] после")
check("double backtick inner longer", "до ``a```b`` после", streaming: false, "p:[]до |[c]a```b|[] после")
check("double backtick unclosed final", "до ``a`b", streaming: false, "p:[]до ``a`b")
check("single backtick unclosed final", "до `код", streaming: false, "p:[]до `код")
check("code keeps literal marks", "`a * b`", streaming: false, "p:[c]a * b")
check("escaped marks stay literal", "\\*не курсив\\*", streaming: false, "p:[]*не курсив*")
print(failures == 0 ? "PASS" : "FAILURES \(failures)")
exit(failures == 0 ? 0 : 1)
'''


def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)
        (path / "main.swift").write_text(MAIN, encoding="utf-8")
        binary = path / "run"
        build = subprocess.run(
            [
                "swiftc",
                str(ROOT / "Sources/Core/Common/JSONValue.swift"),
                str(ROOT / "Sources/Core/Common/LastValueCache.swift"),
                str(ROOT / "Sources/Core/Text/MarkdownParseCache.swift"),
                str(ROOT / "Sources/Core/Models/NoteDocument.swift"),
                str(ROOT / "Sources/Core/Text/MarkdownCodeSyntax.swift"),
                str(ROOT / "Sources/Core/Text/MarkdownParser.swift"),
                str(path / "main.swift"),
                "-o",
                str(binary),
            ],
            capture_output=True,
            text=True,
        )
        if build.returncode != 0:
            sys.stderr.write(build.stderr[-4000:])
            return build.returncode or 1
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        sys.stdout.write(run.stdout)
        sys.stderr.write(run.stderr)
        return run.returncode


if __name__ == "__main__":
    raise SystemExit(main())
