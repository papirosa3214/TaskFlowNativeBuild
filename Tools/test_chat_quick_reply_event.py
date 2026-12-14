#!/usr/bin/env python3
"""Verify the Quick Replies socket payload with production Swift on the host."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
src = (root / "Sources/Core/Realtime/RealtimeEvent.swift").read_text()
notice = re.search(r"(?ms)^public struct ChatQuickRepliesNotice:.*?^}", src)
assert notice, "Production ChatQuickRepliesNotice is missing"
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "main.swift"
    path.write_text("import Foundation\n" + notice.group() + r'''
func parse(_ string: String) -> ChatQuickRepliesNotice? {
    try? JSONDecoder().decode(ChatQuickRepliesNotice.self, from: Data(string.utf8))
}
let notice = parse(#"{"chat_id":"c","message_id":"m","sequence":42}"#)
precondition(notice?.chatID == "c" && notice?.messageID == "m")
precondition(notice?.after == 41)
precondition(parse(#"{"chat_id":"other","message_id":"m","sequence":1}"#)?.after == 0)
precondition(parse(#"{"chat_id":"","message_id":"m","sequence":42}"#) == nil)
precondition(parse(#"{"chat_id":"c","message_id":"","sequence":42}"#) == nil)
precondition(parse(#"{"chat_id":"c","message_id":"m","sequence":0}"#) == nil)
precondition(parse(#"{"chat_id":"c","message_id":"m","sequence":"42"}"#) == nil)
print("6 проверок адресного события пройдены")
''')
    subprocess.run(["swift", str(path)], check=True)
