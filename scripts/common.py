"""Shared paths for building the standalone McArray source release."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ime"
WORK = ROOT / "_tmp/ime"
RUST = WORK / "rust"
META = json.loads((ROOT / "release.json").read_text())
APP = WORK / "DerivedData/Build/Products/Release" / (META["executable"] + ".app")
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def environment():
    for p in [WORK / "tmp", RUST / "target", RUST / "cargo-home", WORK / "clang-cache"]:
        p.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    for key in ["RUSTC", "RUSTDOC", "RUSTUP_TOOLCHAIN", "RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS"]:
        env.pop(key, None)
    env.update(TMPDIR=str(WORK / "tmp"), CARGO_TARGET_DIR=str(RUST / "target"),
               CARGO_HOME=str(RUST / "cargo-home"), RUSTUP_AUTO_INSTALL="0",
               CLANG_MODULE_CACHE_PATH=str(WORK / "clang-cache"),
               SWIFTPM_MODULECACHE_OVERRIDE=str(WORK / "clang-cache"),
               MACOSX_DEPLOYMENT_TARGET="12.0", PYTHONDONTWRITEBYTECODE="1")
    return env


def tool(name):
    found = shutil.which(name)
    if not found and name in {"cargo", "rustc"}:
        candidate = Path.home() / ".cargo/bin" / name
        if candidate.is_file():
            found = str(candidate)
    if not found:
        raise RuntimeError(f"Install the documented build prerequisite first: {name}")
    return found


def run(command, *, cwd=ROOT, log=None):
    result = subprocess.run(list(map(str, command)), cwd=cwd, env=environment(),
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if log:
        Path(log).write_text(result.stdout)
    if result.returncode:
        print(result.stdout[-6000:], file=sys.stderr)
        result.check_returncode()
    return result.stdout


def unregister_build():
    """Undo Xcode's registration of this exact build path, never the installed App."""
    if not (APP / "Contents/Info.plist").is_file() or not (APP / "Contents/MacOS" / META["executable"]).is_file():
        return
    if APP.is_symlink() or not APP.resolve().is_relative_to(WORK.resolve()):
        raise RuntimeError("Unexpected build App path")
    info = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != META["bundle_id"]:
        raise RuntimeError("Unexpected build identity")
    result = subprocess.run([LSREGISTER, "-u", str(APP)], env=environment(), text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (WORK / "registration.log").write_text(result.stdout)
    if result.returncode:
        # A path that was removed by a previous build need not be registered again.
        dump = subprocess.run([LSREGISTER, "-dump"], env=environment(), text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout
        exact_paths = [line.split(":", 1)[1].strip() for line in dump.splitlines()
                       if line.strip().startswith("path:")]
        if "-10814" not in result.stdout or str(APP) in exact_paths:
            result.check_returncode()
