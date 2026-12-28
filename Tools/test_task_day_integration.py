#!/usr/bin/env python3
"""Host regression of TaskDay and the existing task API request contract.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def declaration(text, marker):
    start = text.index(marker)
    opening = text.index('{', start)
    depth = 1
    end = opening + 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]


program = '''import Foundation
enum APIClient {
''' + declaration((ROOT / 'Sources/Core/Networking/APIClient+Tasks.swift').read_text(),
                  'struct NewTaskRequest:') + '''
}
var failures = 0
var checks = 0
func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition { failures += 1; print("FAIL: " + message) }
}
for name in ["Europe/Moscow", "Europe/Berlin", "Asia/Dubai", "Asia/Kolkata", "Asia/Tokyo", "Australia/Perth", "Pacific/Auckland", "America/New_York", "America/Los_Angeles"] {
    let zone = TimeZone(identifier: name)!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let picked = calendar.date(from: DateComponents(year: 2026, month: 10, day: 23))!
    let stored = TaskDay.instant(forPickerDay: picked, deviceTimeZone: zone)
    check(TaskDay.string(from: stored) == "2026-10-23", name + ": selected day survives save")
    let shown = TaskDay.pickerDate(forTaskDay: stored, deviceTimeZone: zone)
    let parts = calendar.dateComponents([.year, .month, .day], from: shown)
    check(parts.year == 2026 && parts.month == 10 && parts.day == 23, name + ": picker displays selected day")
    let savedAgain = TaskDay.string(from: TaskDay.instant(forPickerDay: shown, deviceTimeZone: zone))
    check(savedAgain == "2026-10-23", name + ": round trip")
}
'''
program += '''
let repeated = APIClient.NewTaskRequest(title: "Repeat", runRepeat: "weekly", repeatUntil: "2026-12-31")
let repeatedJSON = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(repeated)) as! [String: Any]
check(repeatedJSON["run_repeat"] as? String == "weekly", "create request includes repeat")
check(repeatedJSON["repeat_until"] as? String == "2026-12-31", "create request includes repeat limit")
let simple = APIClient.NewTaskRequest(title: "Simple")
let simpleJSON = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(simple)) as! [String: Any]
check(simpleJSON["run_repeat"] == nil, "omit absent repeat")
check(simpleJSON["repeat_until"] == nil, "omit absent repeat limit")
check(TaskDay.date(from: "2026-02-30") == nil, "reject impossible date")
check(TaskDay.date(from: "2026-02-28") != nil, "accept valid date")
for name in ["Europe/Berlin", "America/New_York", "Asia/Tokyo"] {
    let zone = TimeZone(identifier: name)!
    let loaded = TaskDay.date(from: "2026-10-23")!
    let shown = TaskDay.pickerDate(forTaskDay: loaded, deviceTimeZone: zone)
    let saved = TaskDay.string(from: TaskDay.instant(forPickerDay: shown, deviceTimeZone: zone))
    check(saved == "2026-10-23", name + ": server round trip")
}
'''
program += '''
print("Task day integration: \\(checks - failures)/\\(checks) passed")
exit(failures == 0 ? 0 : 1)
'''
sources = ['Sources/Core/Common/CalendarDateMath.swift', 'Sources/Core/Common/DateFormats.swift', 'Sources/Core/Common/TaskDay.swift']
with tempfile.TemporaryDirectory(prefix='task-day-integration-') as folder:
    main = Path(folder) / 'main.swift'
    main.write_text(program)
    binary = Path(folder) / 'tests'
    subprocess.run(['swiftc', *[str(ROOT / x) for x in sources], str(main), '-o', str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
