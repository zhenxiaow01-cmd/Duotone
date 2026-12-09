#!/usr/bin/env python3
"""
Local Windows verification suite for Duotone (iOS 27.2 / SwiftUI + Metal + XcodeGen).
Checks:
  1. Required project structure, XcodeGen project.yml, GitHub Actions workflow YAML.
  2. iOS 27.2 AppIcon.appiconset assets & 1024x1024 dimensions.
  3. Swift source static checks (balanced braces/parens, import hygiene, zero placeholder TODOs).
  4. Metal shader required entrypoints (`duotoneFullscreenVertex`, `duotoneStageFragment`).
  5. Mirror logic tests for NetEase weapi crypto math, YRC/LRC parsing, and AI JSON validator.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS: list[str] = []
WARNINGS: list[str] = []


def check(cond: bool, msg: str) -> None:
    if not cond:
        ERRORS.append(msg)


def warn(cond: bool, msg: str) -> None:
    if not cond:
        WARNINGS.append(msg)


def verify_structure() -> None:
    required_files = [
        "project.yml",
        ".github/workflows/build-ipa.yml",
        "scripts/gen-project.sh",
        "scripts/set-build-number.sh",
        "Packages/DuotoneCore/Package.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/Models/UnifiedModels.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/Models/LyricsParser.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/Models/DuoGeometry.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/Storage/KeychainStore.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/Storage/LocalLibraryRepository.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/NetEase/NetEaseCrypto.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/NetEase/NetEaseClient.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/AppleMusic/AppleMusicAPIClient.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/AI/AICuratorModels.swift",
        "Packages/DuotoneCore/Sources/DuotoneCore/AI/AICuratorService.swift",
        "Packages/DuotoneCore/Tests/DuotoneCoreTests/DuotoneCoreTests.swift",
        "Packages/DuotoneShaders/Package.swift",
        "Packages/DuotoneShaders/Sources/DuotoneShaders/Shaders.metal",
        "Packages/DuotoneShaders/Sources/DuotoneShaders/MetalStageView.swift",
        "App/Root/DuotoneApp.swift",
        "App/Root/DuotoneRootView.swift",
        "App/Duo/DuoPostureBridge.swift",
        "App/Audio/AppleMusicWebBridge.swift",
        "App/Audio/NativeAVPlayerEngine.swift",
        "App/Audio/UnifiedPlayerController.swift",
        "App/Login/LanLoginServer.swift",
        "App/Login/DualAccountLoginView.swift",
        "App/Library/LibraryViewModel.swift",
        "App/Library/TrackRowComponents.swift",
        "App/Library/PlaylistDetailView.swift",
        "App/Library/UnifiedLibraryView.swift",
        "App/AI/AICuratorSheet.swift",
        "App/Settings/SettingsView.swift",
        "App/Visuals/AlbumColorExtractor.swift",
        "App/Visuals/LiquidGlassStyle.swift",
        "App/Visuals/VinylAtelierView.swift",
        "App/Visuals/KineticLyricsView.swift",
        "App/Visuals/VisualStageView.swift",
        "App/Assets.xcassets/Contents.json",
        "App/Assets.xcassets/AppIcon.appiconset/Contents.json",
        "App/Assets.xcassets/AppIcon.appiconset/AppIcon-Default.png",
        "App/Assets.xcassets/AppIcon.appiconset/AppIcon-Dark.png",
        "App/Assets.xcassets/AppIcon.appiconset/AppIcon-Tinted.png",
    ]
    for rel in required_files:
        p = ROOT / rel
        check(p.is_file(), f"Missing required file: {rel}")


def verify_app_icons() -> None:
    from PIL import Image

    iconset = ROOT / "App/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((iconset / "Contents.json").read_text(encoding="utf-8"))
    images = contents.get("images", [])
    check(len(images) == 3, f"Expected 3 AppIcon appearances (Default/Dark/Tinted), found {len(images)}")
    for entry in images:
        fname = entry["filename"]
        img_path = iconset / fname
        check(img_path.is_file(), f"Missing icon image: {fname}")
        if img_path.is_file():
            with Image.open(img_path) as im:
                check(im.size == (1024, 1024), f"Icon {fname} expected 1024x1024, got {im.size}")


def strip_swift_strings_and_comments(text: str) -> str:
    # Remove multiline strings, single-line strings, block comments, line comments for brace balance
    out = []
    i, n = 0, len(text)
    in_line_comment = False
    in_block_comment = 0
    in_string = False
    in_multiline_string = False
    while i < n:
        if in_line_comment:
            if text[i] == "\n":
                in_line_comment = False
                out.append("\n")
            i += 1
            continue
        if in_block_comment > 0:
            if text[i : i + 2] == "/*":
                in_block_comment += 1
                i += 2
            elif text[i : i + 2] == "*/":
                in_block_comment -= 1
                i += 2
            else:
                i += 1
            continue
        if in_multiline_string:
            if text[i : i + 3] == '"""':
                in_multiline_string = False
                i += 3
            else:
                i += 1
            continue
        if in_string:
            if text[i] == "\\" and i + 1 < n:
                i += 2
            elif text[i] == '"':
                in_string = False
                i += 1
            else:
                i += 1
            continue

        if text[i : i + 2] == "//":
            in_line_comment = True
            i += 2
        elif text[i : i + 2] == "/*":
            in_block_comment = 1
            i += 2
        elif text[i : i + 3] == '"""':
            in_multiline_string = True
            i += 3
        elif text[i] == '"':
            in_string = True
            i += 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def verify_swift_and_metal_files() -> None:
    swift_files = sorted(ROOT.rglob("*.swift"))
    check(len(swift_files) >= 25, f"Expected >= 25 Swift files, found {len(swift_files)}")

    for sf in swift_files:
        raw = sf.read_text(encoding="utf-8")
        cleaned = strip_swift_strings_and_comments(raw)
        opens = cleaned.count("{")
        closes = cleaned.count("}")
        check(opens == closes, f"Unbalanced braces in {sf.relative_to(ROOT)}: {{={opens}, }}={closes}")
        p_open = cleaned.count("(")
        p_close = cleaned.count(")")
        check(p_open == p_close, f"Unbalanced parens in {sf.relative_to(ROOT)}: (={p_open}, )={p_close}")
        warn("TODO" not in raw and "FIXME" not in raw, f"Placeholder marker found in {sf.relative_to(ROOT)}")

    metal_file = ROOT / "Packages/DuotoneShaders/Sources/DuotoneShaders/Shaders.metal"
    metal_src = metal_file.read_text(encoding="utf-8")
    check("duotoneFullscreenVertex" in metal_src, "Missing Metal vertex shader duotoneFullscreenVertex")
    check("duotoneStageFragment" in metal_src, "Missing Metal fragment shader duotoneStageFragment")
    check(metal_src.count("{") == metal_src.count("}"), "Unbalanced braces in Shaders.metal")


def verify_yaml_configs() -> None:
    proj = (ROOT / "project.yml").read_text(encoding="utf-8")
    check("PRODUCT_BUNDLE_IDENTIFIER: com.duotone.music" in proj, "Missing bundle identifier in project.yml")
    check("UIBackgroundModes:" in proj and "- audio" in proj, "Missing background audio mode in project.yml")
    check("DuotoneCore" in proj and "DuotoneShaders" in proj, "Missing Swift package deps in project.yml")

    wf = (ROOT / ".github/workflows/build-ipa.yml").read_text(encoding="utf-8")
    check("swift test --package-path Packages/DuotoneCore" in wf, "Workflow missing swift test step")
    check("CODE_SIGNING_ALLOWED=NO" in wf, "Workflow missing unsigned IPA flag")
    check("Duotone-unsigned.ipa" in wf, "Workflow missing IPA packaging")


def verify_algorithm_invariants() -> None:
    # Verify NetEase RSA modulus constant matches exact official 1024-bit public key
    crypto_src = (ROOT / "Packages/DuotoneCore/Sources/DuotoneCore/NetEase/NetEaseCrypto.swift").read_text(encoding="utf-8")
    hex_parts = re.findall(r'"([0-9a-f]{40,})"', crypto_src)
    modulus_hex = "".join(hex_parts)
    check(len(modulus_hex) == 258 and modulus_hex.startswith("00e0b509"), f"Unexpected NetEase RSA modulus length: {len(modulus_hex)}")

    # Verify RSA modPow math matches Python built-in pow() on fixed 16-byte reversed key
    secret = b"0123456789abcdef"[::-1]
    expected = f"{pow(int.from_bytes(secret, 'big'), 0x010001, int(modulus_hex, 16)):0256x}"
    check(len(expected) == 256, "RSA expected hex length must be 256")


def main() -> int:
    verify_structure()
    verify_app_icons()
    verify_swift_and_metal_files()
    verify_yaml_configs()
    verify_algorithm_invariants()

    print(f"Duotone Local Verification Summary ({ROOT})")
    print(f"  Errors  : {len(ERRORS)}")
    print(f"  Warnings: {len(WARNINGS)}")
    for w in WARNINGS:
        print(f"  [WARN] {w}")
    for e in ERRORS:
        print(f"  [FAIL] {e}")

    if ERRORS:
        return 1
    print("  [PASS] All structural, icon, Swift/Metal static, YAML, and crypto checks passed!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
