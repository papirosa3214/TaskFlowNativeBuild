#!/usr/bin/env python3
"""Exercise the native callback parser on Mac without an iOS build."""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[1]
src = (root / "Sources/Features/ChatV1/ChatGPTPlanSignIn.swift").read_text()
policy = src[src.index("struct ChatGPTPlanCallback"):src.index("@MainActor")]
stand = r'''
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=ok&code=c&client_id=oaiapp_1", expectedState: "ok")?.code == "c")
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=ok&error=access_denied", expectedState: "ok")?.error == "access_denied")
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=wrong&code=c", expectedState: "ok") == nil)
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=ok&state=ok&code=c", expectedState: "ok") == nil)
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=ok&code=c&error=declined", expectedState: "ok") == nil)
precondition(ChatGPTPlanCallback.validate("http://127.0.0.1/api/auth/callback?state=ok&code=c", expectedState: "ok") == nil)
precondition(ChatGPTPlanCallback.validate("/api/auth/callback?state=ok&code=c", expectedState: nil) == nil)
print("Seven callback cases passed")
'''
with tempfile.TemporaryDirectory(prefix="tf-plan-callback-") as tmp:
    path = pathlib.Path(tmp) / "main.swift"
    path.write_text("import Foundation\n" + policy + stand)
    subprocess.run(["swift", str(path)], check=True)
