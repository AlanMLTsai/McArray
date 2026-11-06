#!/usr/bin/env python3
"""Build the arm64 macOS App without installing or activating it."""
from __future__ import annotations

import json
import platform
import runpy
import shutil
import sys

sys.dont_write_bytecode = True
from common import APP, META, ROOT, RUST, SOURCE, WORK, run, sha, tool, unregister_build


def main():
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise SystemExit("This release requires an Apple Silicon Mac and full Xcode.")
    WORK.mkdir(parents=True, exist_ok=True)
    cargo, rustc = tool("cargo"), tool("rustc")
    rust_version = run([rustc, "+" + META["rust_version"], "--version"], cwd=SOURCE / "rust-core").strip()
    xcode = run(["xcodebuild", "-version"]).strip()
    sysroot = run([rustc, "+" + META["rust_version"], "--print", "sysroot"], cwd=SOURCE / "rust-core").strip()
    from pathlib import Path
    notice = Path(sysroot) / "share/doc/rust/COPYRIGHT-library.html"
    if not notice.is_file():
        raise RuntimeError("Rust standard-library license file is missing from the installed toolchain.")
    shutil.copy2(notice, SOURCE / "RustStandardLibraryNotices.html")
    icons = SOURCE / "Images"
    (icons / "OpenVanilla.xcassets/AppIcon.appiconset").mkdir(parents=True, exist_ok=True)
    icon_tool = WORK / "generate-icons"
    run(["xcrun", "swiftc", "-module-cache-path", WORK / "clang-cache",
         ROOT / "scripts/generate_icons.swift", "-o", icon_tool], log=WORK / "icons-build.log")
    run([icon_tool, icons], log=WORK / "icons.log")
    run([cargo, "+" + META["rust_version"], "build", "--offline", "--locked", "--release"],
        cwd=SOURCE / "rust-bridge", log=WORK / "rust-build.log")
    namespace = runpy.run_path(str(SOURCE / "scripts/generate_project.py"))
    license_ref = namespace["file"]("RustStandardLibraryNotices.html", "text.html")
    namespace["resources"].append(namespace["build"](license_ref))
    namespace["objects"][namespace["main"]]["children"].insert(-1, license_ref)
    for obj in namespace["objects"].values():
        settings = obj.get("buildSettings", {})
        if "PRODUCT_NAME" in settings:
            settings["OTHER_LDFLAGS"] = ["$(inherited)",
                "$(SRCROOT)/../_tmp/ime/rust/target/release/libarray30_bridge.a", "-lSystem", "-lc", "-lm"]
    project = SOURCE / (META["executable"] + ".xcodeproj")
    lock = project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    lock.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(SOURCE / "Package.resolved", lock)
    (project / "project.pbxproj").write_text('// !$*UTF8*$!\n' + namespace["serialize"]({
        "archiveVersion": 1, "classes": {}, "objectVersion": 56,
        "objects": namespace["objects"], "rootObject": namespace["project"],
    }) + "\n")
    command = ["xcodebuild", "build", "-project", project, "-scheme", META["executable"],
               "-configuration", "Release", "-destination", "platform=macOS,arch=arm64",
               "-derivedDataPath", WORK / "DerivedData", "-clonedSourcePackagesDirPath", WORK / "SourcePackages",
               "-packageCachePath", WORK / "package-cache", "-skipPackageUpdates",
               "-onlyUsePackageVersionsFromResolvedFile", "COMPILER_INDEX_STORE_ENABLE=NO",
               "CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual"]
    try:
        run(command, cwd=SOURCE, log=WORK / "xcodebuild.log")
    finally:
        unregister_build()
    run(["codesign", "--force", "--sign", "-", "--options", "runtime", "--timestamp=none", APP])
    run(["codesign", "--verify", "--deep", "--strict", APP])
    unregister_build()
    result = {"name": META["name"], "version": META["version"], "build": META["build"],
              "app": str(APP.relative_to(ROOT)), "installed": False,
              "rust": rust_version, "xcode": xcode, "macos": platform.mac_ver()[0],
              "executable_sha256": sha(APP / "Contents/MacOS" / META["executable"])}
    (WORK / "build-result.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print("Built:", APP.relative_to(ROOT))


if __name__ == "__main__":
    main()
