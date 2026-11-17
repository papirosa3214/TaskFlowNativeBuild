#!/usr/bin/env python3
"""Живой ход MarkdownParser: открытый маркер сразу стиль, закрытый — конец стиля.

Готовый текст без второй пары остаётся буквальным. Хост, без симулятора.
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

func check(_ name: String, _ source: String, streaming: Bool, _ want: String) {
    let got = dump(source, streaming: streaming)
    if got != want {
        fputs("FAIL \(name)\n want \(want)\n got  \(got)\n", stderr)
        exit(1)
    }
    print("ok \(name)")
}

check("stream bold tail", "Это **жир", streaming: true, "p:[]Это |[b]жир")
check("stream bold closed", "Это **жир** после", streaming: true, "p:[]Это |[b]жир|[] после")
check("finished open stays plain", "Это **жир", streaming: false, "p:[]Это |[]жир")
check("stream strike", "до ~~зач", streaming: true, "p:[]до |[s]зач")
check("stream code", "до `код", streaming: true, "p:[]до |[c]код")
check("stream link", "до [текст", streaming: true, "p:[]до |[a]текст")
check("not italic space", "a * b", streaming: true, "p:[]a * b")
check("stream fence", "```swift\nlet x = 1", streaming: true, "code:[]let x = 1")
check("finished fence raw", "```swift\nlet x = 1", streaming: false, "p:[c]|[]`swift\nlet x = 1")
print("PASS")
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
