#!/usr/bin/env python3
"""Host-тест троттлинга частичного распознавания (DictationPartialPolicy).

Логика превью диктовки не требует iOS: policy — чистый Swift на Foundation,
поэтому проверяется на хосте, без симулятора (правило AGENT-CYCLE: логику
проверяем host-тестом, симулятор — только по поручению).

Покрывает:
  * выключенный флаг «слова расшифровываются сразу» (проходов нет вовсе);
  * шаг ~0.4 с и бюджет нового звука в СЕКУНДАХ, одинаковый на 48 и 16 кГц;
  * окно maximumDuration (и то, что reset+start его действительно заводят);
  * серию ошибок: упавший проход не съедает звук, после трёх — пауза, успех
    возвращает обычный шаг.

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

// ---- флаг владельца: выключено — проходов нет ----
var off = DictationPartialPolicy()
off.start(at: 0)
check("disabled beats audio", off.shouldRun(now: 1.0, sampleCount: 999_999, isRunning: false,
                                             sampleRate: 48000, isEnabled: false), false)
check("disabled beats first pass", off.shouldRun(now: 0.1, sampleCount: 48000, isRunning: false,
                                                 sampleRate: 48000, isEnabled: false), false)
check("enabled first pass", off.shouldRun(now: 0.1, sampleCount: 48000, isRunning: false,
                                          sampleRate: 48000, isEnabled: true), true)

// ---- бюджет нового звука считается в секундах, а не в сэмплах ----
let defaults = DictationPartialPolicy()
check("default interval 0.4", defaults.interval == 0.4, true)
check("default new audio 0.25s", defaults.minimumNewDuration == 0.25, true)
check("budget at 48k", defaults.requiredNewSamples(sampleRate: 48000) == 12000, true)
check("budget at 16k", defaults.requiredNewSamples(sampleRate: 16000) == 4000, true)

// ---- шаг проходов на реальной частоте микрофона (48 кГц) ----
var p = DictationPartialPolicy()
check("no audio", p.shouldRun(now: 0, sampleCount: 0, isRunning: false, sampleRate: 48000), false)
p.start(at: 0)
check("first batch", p.shouldRun(now: 0.1, sampleCount: 12000, isRunning: false, sampleRate: 48000), true)
p.markRan(now: 0.1, sampleCount: 12000)

// 0.2 с спустя — рано по интервалу, хотя звук есть
check("too soon at 0.3s", p.shouldRun(now: 0.3, sampleCount: 24000, isRunning: false, sampleRate: 48000), false)
// 0.45 с спустя — проход разрешён: слова идут каждые ~0.4 с, а не после стопа
check("interval passed at 0.55s", p.shouldRun(now: 0.55, sampleCount: 24000, isRunning: false, sampleRate: 48000), true)
p.markRan(now: 0.55, sampleCount: 24000)

// прошло много времени, но нового звука 0.1 с (<0.25) — рано
check("little new audio", p.shouldRun(now: 1.5, sampleCount: 28800, isRunning: false, sampleRate: 48000), false)
// +0.33 с нового звука — можно
check("enough new audio", p.shouldRun(now: 1.5, sampleCount: 40000, isRunning: false, sampleRate: 48000), true)
p.markRan(now: 1.5, sampleCount: 40000)

check("already running", p.shouldRun(now: 2.0, sampleCount: 60000, isRunning: true, sampleRate: 48000), false)

// ---- та же политика на 16 кГц: бюджет пересчитывается, а не «залипает» ----
var q = DictationPartialPolicy()
q.start(at: 0)
check("16k first pass", q.shouldRun(now: 0.05, sampleCount: 4000, isRunning: false, sampleRate: 16000), true)
q.markRan(now: 0.05, sampleCount: 4000)
check("16k too soon", q.shouldRun(now: 0.2, sampleCount: 16000, isRunning: false, sampleRate: 16000), false)
check("16k ok", q.shouldRun(now: 0.5, sampleCount: 16000, isRunning: false, sampleRate: 16000), true)

// ---- окно maximumDuration: заводится только если reset идёт ДО start ----
var w = DictationPartialPolicy()
w.reset()
w.start(at: 0)
check("window inside", w.shouldRun(now: 39, sampleCount: 2_000_000, isRunning: false, sampleRate: 48000), true)
check("past maximum", w.shouldRun(now: 41, sampleCount: 2_000_000, isRunning: false, sampleRate: 48000), false)

// ---- ошибки: упавший проход не съедает накопленный звук ----
var f = DictationPartialPolicy()
f.start(at: 0)
check("failure case first", f.shouldRun(now: 0.1, sampleCount: 12000, isRunning: false, sampleRate: 48000), true)
f.markRan(now: 0.1, sampleCount: 12000)
f.markFailed(now: 0.12)
// будь бюджет съеден, здесь было бы false (12000-12000 < 12000)
check("failure keeps audio", f.shouldRun(now: 0.6, sampleCount: 12000, isRunning: false, sampleRate: 48000), true)
check("failure counted", f.failureCount == 1, true)

// ---- серия провалов: пауза вместо холостого круга, успех её снимает ----
var b = DictationPartialPolicy()
b.start(at: 0)
b.markRan(now: 0.1, sampleCount: 12000); b.markFailed(now: 0.11)
b.markRan(now: 0.51, sampleCount: 24000); b.markFailed(now: 0.52)
b.markRan(now: 0.92, sampleCount: 36000); b.markFailed(now: 0.93)
check("three failures back off", b.effectiveInterval == 1.2, true)
check("backoff blocks 0.5s", b.shouldRun(now: 1.43, sampleCount: 36000, isRunning: false, sampleRate: 48000), false)
check("backoff opens at 1.2s", b.shouldRun(now: 2.18, sampleCount: 36000, isRunning: false, sampleRate: 48000), true)
b.markSucceeded()
check("success restores", b.effectiveInterval == 0.4 && b.failureCount == 0, true)

// ---- слова частичного текста ----
let w1 = DictationWordReveal.words(in: "  привет   мир ")
check("words split", w1 == ["привет", "мир"], true)
let (m1, f1) = DictationWordReveal.merged(previous: ["привет"], current: ["привет", "мир", "как"])
check("prefix kept", m1.count == 3 && f1 == 1, true)
let (m2, f2) = DictationWordReveal.merged(previous: ["привет", "мир"], current: ["привет", "мир"])
check("nothing new", m2.count == 2 && f2 == 2, true)
let (m3, f3) = DictationWordReveal.merged(previous: ["привет", "мир"], current: ["привет", "мiр", "как"])
check("rewrite restarts at divergence", m3.count == 3 && f3 == 1, true)
let (m4, f4) = DictationWordReveal.merged(previous: ["а", "б"], current: ["в"])
check("shorter current", m4 == ["в"] && f4 == 0, true)
let empty = DictationWordReveal.words(in: "   ")
check("empty text", empty.isEmpty, true)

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
