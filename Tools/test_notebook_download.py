#!/usr/bin/env python3
"""Exercise Notebook's production download allowlist on the macOS host."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
policy = root / "Sources/Features/Knowledge/NotebookDownloadPolicy.swift"
with tempfile.TemporaryDirectory() as work:
    temp = Path(work)
    runner = temp / "main.swift"
    runner.write_text(
        """import Foundation

let base = URL(string: "http://192.168.1.110:3000/research/")!
let plain = URL(string: "https://notebook.example/research/")!
func allows(_ candidate: String, _ origin: URL = base, _ method: String = "GET") -> Bool {
    NotebookDownloadPolicy.allows(URL(string: candidate)!, method: method, origin: origin)
}
let valid = "http://192.168.1.110:3000/research/api/artifacts/be7e0b0c-cbd1/download"
precondition(allows(valid))
precondition(!allows(valid, base, "POST"))
let original = "http://192.168.1.110:3000/research/api/library/materials/aabbcc123/original"
precondition(allows(original))
precondition(!allows(original,base,"POST"))
precondition(!allows(original+"?redirect=1"))
precondition(!allows("http://192.168.1.110:3000/research/api/library/materials/a%2F..%2Fb/original"))
precondition(!allows("http://attacker.example:3000/research/api/library/materials/aabbcc123/original"))
precondition(NotebookDownloadPolicy.validContentType("application/octet-stream",for:URL(string:original)!))
precondition(!NotebookDownloadPolicy.validContentType("text/html",for:URL(string:original)!))
precondition(NotebookDownloadPolicy.filename("../../Договор.pdf",for:URL(string:original)!) == "Договор.pdf")
precondition(NotebookDownloadPolicy.filename("payload.exe",for:URL(string:original)!) == "payload.bin")

precondition(allows("https://notebook.example:443/research/api/artifacts/3/download", plain))
for invalid in [
    "https://192.168.1.110:3000/research/api/artifacts/3/download",
    "http://192.168.1.110:3001/research/api/artifacts/3/download",
    "http://attacker.example:3000/research/api/artifacts/3/download",
    "http://chosen@192.168.1.110:3000/research/api/artifacts/3/download",
    "http://192.168.1.110:3000/api/artifacts/3/download",
    "http://192.168.1.110:3000/research/api/artifacts/3/raw",
    "http://192.168.1.110:3000/research/api/artifacts/3%2F..%2F4/download",
    "http://192.168.1.110:3000/research/api/artifacts/3/download?redirect=1",
    "http://192.168.1.110:3000/research/api/artifacts/3/download#fragment",
] {
    precondition(!allows(invalid), invalid)
}
precondition(NotebookDownloadPolicy.markdownFilename("../../Итог.md") == "Итог.md")
precondition(NotebookDownloadPolicy.markdownFilename("folder\\\\report.markdown") == "report.md")
precondition(NotebookDownloadPolicy.markdownFilename("notebook.html") == "notebook.md")
precondition(NotebookDownloadPolicy.markdownFilename("..") == "Исследование.md")
precondition(NotebookDownloadPolicy.markdownFilename("download") == "Исследование.md")
let longName = NotebookDownloadPolicy.markdownFilename(String(repeating: "📒", count: 160) + ".markdown")
precondition(longName.hasSuffix(".md") && longName.utf8.count <= 227)
print("Notebook download: exact same-origin Markdown route and safe file names")
""",
        encoding="utf-8",
    )
    exe = temp / "test-notebook"
    subprocess.run(["swiftc", str(policy), str(runner), "-o", str(exe)], check=True)
    subprocess.run([exe], check=True)
