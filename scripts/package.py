#!/usr/bin/env python3
"""Create and verify an unsigned installer; never install it."""
from __future__ import annotations

import datetime
import json
import plistlib
import shutil
import stat
import subprocess
import sys
import xml.etree.ElementTree as ET

sys.dont_write_bytecode = True
from common import APP, META, ROOT, SOURCE, WORK, environment, run, sha, unregister_build


def inventory(folder):
    result = {}
    for path in sorted(folder.rglob("*")):
        if path.is_symlink():
            raise RuntimeError("Unexpected symlink: " + str(path))
        result[str(path.relative_to(folder))] = {
            "mode": stat.S_IMODE(path.stat().st_mode),
            "sha256": sha(path) if path.is_file() else None,
        }
    return result


def main():
    checks = []

    def check(name, ok):
        if not ok:
            raise RuntimeError(name)
        checks.append(name)

    info = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
    for key, value in {"CFBundleIdentifier": META["bundle_id"], "TISInputSourceID": META["bundle_id"],
                       "CFBundleName": META["name"], "CFBundleDisplayName": META["name"],
                       "CFBundleShortVersionString": META["version"], "CFBundleVersion": META["build"],
                       "CFBundleExecutable": META["executable"]}.items():
        check(key, info.get(key) == value)
    binary = APP / "Contents/MacOS" / META["executable"]
    build = json.loads((WORK / "build-result.json").read_text())
    check("built executable", sha(binary) == build["executable_sha256"])
    check("arm64", run(["lipo", "-archs", binary]).strip() == "arm64")
    run(["codesign", "--verify", "--deep", "--strict", APP])
    check("ad-hoc signing", "Signature=adhoc" in run(["codesign", "-dv", "--verbose=4", APP]))
    check("no integration test entry", b"A30RunIntegrationTests" not in binary.read_bytes())
    expected = {p.name: sha(p) for p in (SOURCE / "DataTables").rglob("*.cin")}
    actual = {p.name: sha(p) for p in APP.rglob("*.cin")}
    check("dictionary contents", expected == actual)
    for language in ["en", "zh-Hant"]:
        strings = APP / f"Contents/Resources/{language}.lproj/InfoPlist.strings"
        names = plistlib.loads(run(["plutil", "-convert", "xml1", "-o", "-", strings]).encode())
        check(language + " name", names.get("CFBundleDisplayName") == META["name"])
    work = WORK / ("package-" + datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    relative = META["install_path"].lstrip("/")
    payload = work / "root" / relative
    payload.parent.mkdir(parents=True)
    shutil.copytree(APP, payload)
    original = inventory(APP)
    check("staged contents", inventory(payload) == original)
    component = work / "components.plist"
    component.write_bytes(plistlib.dumps([{"RootRelativeBundlePath": relative,
        "BundleIsRelocatable": False, "BundleIsVersionChecked": True,
        "BundleHasStrictIdentifier": True, "BundleOverwriteAction": "upgrade"}]))
    inner = work / (META["slug"] + ".pkg")
    run(["pkgbuild", "--root", work / "root", "--component-plist", component,
         "--identifier", META["installer_id"], "--version", META["version"],
         "--install-location", "/", "--ownership", "recommended", inner], log=work / "pkgbuild.log")
    distribution = ET.Element("installer-gui-script", {"minSpecVersion": "2"})
    title = META["name"] + "輸入法（macOS）"
    ET.SubElement(distribution, "title").text = title
    ET.SubElement(distribution, "options", {"customize": "never", "require-scripts": "false", "hostArchitectures": "arm64"})
    ET.SubElement(distribution, "domains", {"enable_localSystem": "true", "enable_currentUserHome": "false", "enable_anywhere": "false"})
    outline = ET.SubElement(distribution, "choices-outline")
    ET.SubElement(outline, "line", {"choice": "maixiang"})
    choice = ET.SubElement(distribution, "choice", {"id": "maixiang", "visible": "false", "enabled": "false", "selected": "true", "title": title})
    ET.SubElement(choice, "pkg-ref", {"id": META["installer_id"]})
    ET.SubElement(distribution, "pkg-ref", {"id": META["installer_id"], "version": META["version"], "onConclusion": "None"}).text = inner.name
    resources = work / "resources"
    resources.mkdir()
    (resources / "welcome.html").write_text(f'''<!doctype html><html lang="zh-Hant"><meta charset="utf-8">
<style>body{{font:16px/1.65 system-ui}}</style><h1>{META['name']} {META['version']}</h1>
<p>獨立維護的 macOS 行列30輸入法，適用 Apple Silicon Mac。</p>
<p>既有使用者可直接更新，設定、個人詞庫及常用符號保留。安裝完成後請保存工作，登出再登入。</p>
<p>首次安裝請到系統設定的鍵盤頁面加入「麥香行列」。詳細步驟請見下載頁的安裝說明。</p>
<p>本安裝包未使用 Apple Developer ID 簽署，亦未經 Apple 公證。</p>
<p>以 OpenVanilla 為基礎，使用 Rust 核心，注音查字資料來自小麥注音。感謝行列碼表及開源專案的貢獻。</p></html>''')
    ET.SubElement(distribution, "welcome", {"file": "welcome.html", "mime-type": "text/html"})
    xml = work / "Distribution.xml"
    ET.indent(distribution)
    ET.ElementTree(distribution).write(xml, encoding="utf-8", xml_declaration=True)
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    package = dist / f"{META['slug']}-{META['version']}-mac-arm64.pkg"
    run(["productbuild", "--distribution", xml, "--package-path", work, "--resources", resources, package], log=work / "productbuild.log")
    expanded = work / "expanded"
    run(["pkgutil", "--expand-full", package, expanded])
    descriptions = list(expanded.rglob("PackageInfo"))
    check("single component", len(descriptions) == 1)
    description = ET.parse(descriptions[0]).getroot()
    check("installer identity", description.get("identifier") == META["installer_id"])
    check("installer version", description.get("version") == META["version"])
    check("fixed install root", description.get("install-location") == "/")
    check("no install scripts", description.find("scripts") is None)
    check("no automatic restart", description.get("postinstall-action") == "none")
    unpacked = descriptions[0].parent / "Payload" / relative
    check("one App", list(expanded.rglob("*.app")) == [unpacked])
    check("all files and permissions", inventory(unpacked) == original)
    run(["codesign", "--verify", "--deep", "--strict", unpacked])
    signature = subprocess.run(["pkgutil", "--check-signature", str(package)], env=environment(),
                               text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    check("unsigned installer", "Status: no signature" in signature.stdout)
    package.with_suffix(".pkg.sha256").write_text(f"{sha(package)}  {package.name}\n")
    result = {"checks": checks, "package": str(package.relative_to(ROOT)), "sha256": sha(package),
              "files": len([v for v in original.values() if v["sha256"]]), "installed": False,
              "signing": "ad-hoc App; unsigned installer; not notarized"}
    (work / "validation.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(f"PASS {len(checks)} checks:", package.relative_to(ROOT))


if __name__ == "__main__":
    try:
        main()
    finally:
        unregister_build()
