#!/usr/bin/env python3
"""Host-тест троттлинга частичного распознавания (DictationPartialPolicy).

Логика превью диктовки не требует iOS: policy — чистый Swift на Foundation,
поэтому проверяется на хосте, без симулятора (правило AGENT-CYCLE: логику
проверяем host-тестом, симулятор — только по поручению).

Запуск: python3 Tools/test_dictation_partial.py
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
POLICY = ROOT / "Sources/Core/Speech/DictationPartialPolicy.swift"

HARNESS = r"""
import Foundation

var failures = 0
func check(_ name: String, _ got: Bool, _ want: Bool) {
    let ok = got == want
    if !ok { failures += 1 }
    print("\(ok ? "PASS" : "FAIL") \(name): got=\(got) want=\(want)")
}

var policy = DictationPartialPolicy(interval: 0.7, minimumNewSamples: 8000, maximumDuration: 40)

// до старта и без звука прохода нет
check("no audio", policy.shouldRun(now: 0, sampleCount: 0, isRunning: false, sampleRate: 16000), false)

// первая порция: 0.5 с звука — можно
policy.start(at: 0)
check("first batch", policy.shouldRun(now: 0.1, sampleCount: 8000, isRunning: false, sampleRate: 16000), true)
policy.markRan(now: 0.1, sampleCount: 8000)

// 0.4 с спустя — рано по интервалу, даже если звук есть
check("too soon", policy.shouldRun(now: 0.5, sampleCount: 16384, isRunning: false, sampleRate: 16000), false)

// 1.0 с спустя и звука хватает — можно
check("interval passed", policy.shouldRun(now: 1.0, sampleCount: 16384, isRunning: false, sampleRate: 16000), true)
policy.markRan(now: 1.0, sampleCount: 16384)

// 1.9 с спустя, но нового звука мало (2000 < 8000) — рано
check("little new audio", policy.shouldRun(now: 1.9, sampleCount: 18384, isRunning: false, sampleRate: 16000), false)

// предыдущий проход ещё идёт — второй не запускаем
check("already running", policy.shouldRun(now: 2.0, sampleCount: 32000, isRunning: true, sampleRate: 16000), false)

// за пределом maximumDuration — превью замирает
check("past maximum", policy.shouldRun(now: 41, sampleCount: 200000, isRunning: false, sampleRate: 16000), false)

// reset и новый старт снова разрешают проход
policy.reset()
policy.start(at: 100)
check("after reset", policy.shouldRun(now: 100.1, sampleCount: 8000, isRunning: false, sampleRate: 16000), true)

print("FAILURES=\(failures)")
exit(failures == 0 ? 0 : 1)
"""


def main() -> int:
    if not POLICY.exists():
        print(f"нет файла {POLICY}")
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        source = pathlib.Path(tmp) / "main.swift"
        source.write_text(HARNESS)
        binary = pathlib.Path(tmp) / "policy"
        compile_ = subprocess.run(
            ["xcrun", "swiftc", "-j", "1", "-O", str(POLICY), str(source), "-o", str(binary)],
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
