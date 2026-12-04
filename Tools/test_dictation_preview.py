#!/usr/bin/env python3
"""Host-тест склейки текста живого превью (DictationPreviewText).

Зачем: 04.12.2026 владелец заметил, что промежуточные слова при диктовке
выходят кривыми, а после отпускания микрофона становятся нормальными.
Причина — превью перечитывало накопленный звук заново со свежим декодером.
Теперь превью копит текст окнами (`SlidingWindowAsrManager`), и в нём есть
подтверждённая часть, которую нельзя переписывать, и плавающая, которую
следующее окно заменит.

Проверяется только чистая склейка, без iOS: покрытие — пустые части, края,
порядок слов и то, что пустое обновление не затирает показанное.
"""

import pathlib
import subprocess
import sys
import tempfile

SOURCE = pathlib.Path(
    "/Users/max/Проекты/TaskFlowNativeBuild/Sources/Core/Speech/DictationPreviewText.swift"
)

HARNESS = r"""
import Foundation

var failures = 0
func check(_ name: String, _ value: Bool, _ expected: Bool = true) {
    if value != expected {
        print("ПРОВАЛ: \(name) — получено \(value), ждали \(expected)")
        failures += 1
    }
}

// ---- пустое превью ----
let empty = DictationPreviewText()
check("empty display", empty.display.isEmpty, true)
check("empty is empty", empty.isEmpty, true)

// ---- только плавающее: на старте подтверждённого ещё нет ----
let volatileOnly = DictationPreviewText(volatile: "привет как")
check("volatile only", volatileOnly.display == "привет как", true)
check("volatile not empty", volatileOnly.isEmpty, false)

// ---- только подтверждённое: пауза, плавающее пустое ----
let confirmedOnly = DictationPreviewText(confirmed: "привет")
check("confirmed only", confirmedOnly.display == "привет", true)

// ---- обе части: ровно один пробел ----
let both = DictationPreviewText(confirmed: "привет как", volatile: "дела")
check("both parts", both.display == "привет как дела", true)

// ---- края: пробелы и переводы строк не дают двойных пробелов ----
let padded = DictationPreviewText(confirmed: "  привет \n", volatile: " дела  ")
check("trimmed edges", padded.display == "привет дела", true)

// ---- пробельное плавающее не добавляет хвостового пробела ----
let blankTail = DictationPreviewText(confirmed: "привет", volatile: "   ")
check("blank tail", blankTail.display == "привет", true)

// ---- плавающее, которое стало пустым, не затирает подтверждённое ----
var live = DictationPreviewText(confirmed: "привет как", volatile: "дела")
let before = live.display
live.volatile = ""
check("volatile cleared keeps confirmed", live.display == "привет как", true)
check("volatile cleared changes text", live.display != before, true)

// ---- следующее окно подтвердило плавающее: текст не задваивается ----
var step = DictationPreviewText(confirmed: "привет", volatile: "как")
step.confirmed = "привет как"
step.volatile = "дела"
check("confirm promotes without duplication", step.display == "привет как дела", true)

// ---- слова для пословной анимации ----
let words = DictationWordReveal.words(in: "  привет   как\nдела ")
check("words split", words == ["привет", "как", "дела"], true)
check("empty text words", DictationWordReveal.words(in: "   ").isEmpty, true)

// ---- анимация: общий префикс сохраняет позиции ----
let (merged, firstNew) = DictationWordReveal.merged(
    previous: ["привет", "как"], current: ["привет", "как", "дела"])
check("merge words", merged == ["привет", "как", "дела"], true)
check("merge firstNew", firstNew == 2, true)

let (restart, restartIndex) = DictationWordReveal.merged(
    previous: ["привет", "мир"], current: ["привет", "мiр", "как"])
check("rewrite restarts at divergence", restart.count == 3 && restartIndex == 1, true)

print("FAILURES=\(failures)")
exit(failures == 0 ? 0 : 1)
"""


def main() -> int:
    if not SOURCE.exists():
        print(f"нет файла {SOURCE}")
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        harness = pathlib.Path(tmp) / "main.swift"
        harness.write_text(HARNESS)
        binary = pathlib.Path(tmp) / "preview"
        compile_ = subprocess.run(
            ["xcrun", "swiftc", "-j", "1", "-O", str(SOURCE), str(harness), "-o", str(binary)],
            capture_output=True,
            text=True,
        )
        if compile_.returncode != 0:
            print("КОМПИЛЯЦИЯ УПАЛА:")
            print(compile_.stderr[-2000:])
            return 1
        run = subprocess.run([str(binary)], capture_output=True, text=True)
        print(run.stdout, end="")
        if run.stderr.strip():
            print(run.stderr[-1000:])
        print("---")
        print("OK" if run.returncode == 0 else "ПРОВАЛ")
        return run.returncode


if __name__ == "__main__":
    sys.exit(main())
