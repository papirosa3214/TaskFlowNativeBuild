#!/usr/bin/env python3
"""Check the real installer against a fake GitHub and fake Xcode/device."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
script = root / "install-iphone.sh"
with tempfile.TemporaryDirectory(prefix="tf-iphone-github-") as directory:
    d = Path(directory).resolve()
    upstream, local, home = [d / name for name in ("upstream", "local", "home")]
    bin_dir = home / "bin"
    bin_dir.mkdir(parents=True)
    env = dict(os.environ, HOME=str(home), CONFIG="Release", GIT_CONFIG_NOSYSTEM="1",
               GIT_AUTHOR_NAME="Fixture", GIT_AUTHOR_EMAIL="fixture@example.test",
               GIT_COMMITTER_NAME="Fixture", GIT_COMMITTER_EMAIL="fixture@example.test",
               FIXTURE_LOG=str(d / "build.log"), FIXTURE_LOCAL=str(local))
    def run(*cmd, cwd=None, check=True):
        return subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True, check=check)

    def exe(name, body):
        path = bin_dir / name
        path.write_text("#!/bin/bash\nset -eu\n"+body)
        path.chmod(0o755)

    run("git", "init", "-q", "-b", "main", str(upstream))
    (upstream / "Sources").mkdir()
    (upstream / "Sources" / "version").write_text("github-v1\n")
    (upstream / "project.yml").write_text("name: TaskFlow\n")
    run("git", "add", ".", cwd=upstream)
    run("git", "commit", "-qm", "GitHub version 1", cwd=upstream)
    run("git", "clone", "-q", str(upstream), str(local))
    (local / "Sources" / "version").write_text("local-only commit\n")
    run("git", "commit", "-qam", "Local unpushed commit", cwd=local)
    local_head = run("git", "rev-parse", "HEAD", cwd=local).stdout
    (local / "Sources" / "version").write_text("dirty local file\n")
    (local / "Sources" / "not-in-github").write_text("untracked\n")
    (upstream / "Sources" / "version").write_text("github-v2\n")
    run("git", "commit", "-qam", "GitHub version 2", cwd=upstream)
    github_head = run("git", "rev-parse", "HEAD", cwd=upstream).stdout.strip()
    run("git", "config", "--global", f"url.file://{upstream}.insteadOf",
        "https://github.com/papirosa3214/TaskFlowNativeBuild.git")
    shutil.copy2(script, local / script.name)
    exe("pgrep", "exit 1\n")
    exe("xcodegen", '''
        test "$(cat Sources/version)" = github-v2
        test ! -e Sources/not-in-github
        test "$PWD" != "$FIXTURE_LOCAL"
        printf 'generate %s\n' "$PWD" >> "$FIXTURE_LOG"
        mkdir -p TaskFlow.xcodeproj
    ''')
    exe("xcodebuild", '''
        test "$(cat Sources/version)" = github-v2
        test ! -e Sources/not-in-github
        while [ "$1" != "-destination" ]; do shift; done
        test "$2" = generic/platform=iOS
        while [ "$1" != "-derivedDataPath" ]; do shift; done
        test "$2" = "$FIXTURE_LOCAL/build_device"
        [ ! -e "$FIXTURE_LOCAL/fail-build" ] || exit 17
        mkdir -p "$2/Build/Products/Release-iphoneos/TaskFlow.app"
        printf 'build %s\n' "$PWD" >> "$FIXTURE_LOG"
    ''')
    exe("xcrun", '''
        printf '%s\n' "$*" >> "$FIXTURE_LOG"
        if [ "$3" = install ]; then
          test "$7" = "$FIXTURE_LOCAL/build_device/Build/Products/Release-iphoneos/TaskFlow.app"
          [ ! -e "$FIXTURE_LOCAL/offline-iphone" ] || exit 32
        fi
    ''')
    result = run("bash", "./install-iphone.sh", cwd=local, check=False)
    assert result.returncode == 0, (result.stdout, result.stderr)
    assert github_head in result.stdout, result.stdout
    log = (d / "build.log").read_text()
    assert log.count("device install app") == 1 and log.count("build ") == 1, log
    assert (local / "Sources" / "version").read_text() == "dirty local file\n"
    assert (local / "Sources" / "not-in-github").exists()
    assert run("git", "rev-parse", "HEAD", cwd=local).stdout == local_head
    assert not (local / "build_device" / ".github-iphone-install").exists()
    preflight = run("bash", "./install-iphone.sh", "--source-only", cwd=local)
    assert github_head in preflight.stdout and (d / "build.log").read_text() == log
    (local / "offline-iphone").touch()
    offline = run("bash", "./install-iphone.sh", cwd=local, check=False)
    assert offline.returncode == 32 and "Сборка готова" in offline.stdout, (offline.returncode, offline.stdout, offline.stderr)
    assert "xcrun devicectl device install app" in offline.stdout
    log = (d / "build.log").read_text()
    assert log.count("device install app") == 2 and log.count("process launch") == 1, log
    (local / "offline-iphone").unlink()
    (local / "fail-build").touch()
    failed_build = run("bash", "./install-iphone.sh", cwd=local, check=False)
    assert failed_build.returncode == 17 and "device install" not in failed_build.stdout
    assert (d / "build.log").read_text().count("device install app") == 2
    assert not (local / "build_device" / ".github-iphone-install").exists()
    log = (d / "build.log").read_text()
    upstream.rename(d / "gone")
    failed = run("bash", "./install-iphone.sh", cwd=local, check=False)
    assert failed.returncode != 0 and (d / "build.log").read_text() == log
    assert not (local / "build_device" / ".github-iphone-install").exists()
    print("GitHub source only, local work preserved, offline and compiler failure stop installation, no real device used")
