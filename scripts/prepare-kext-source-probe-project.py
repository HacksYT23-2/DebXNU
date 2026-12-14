#!/usr/bin/env python3
"""Apply probe-only removal of ancillary build phases to copied Xcode projects."""
from __future__ import annotations
import argparse
from pathlib import Path
import re
import sys

RULES = {
    "IOPCIFamily": (
        "IOPCIFamily.xcodeproj/project.pbxproj",
        None, None, None,
        "strip only BridgeOS availability annotations from the copied headers; retain other platform availability annotations",
    ),
    "IOStorageFamily": (
        "IOStorageFamily.xcodeproj/project.pbxproj",
        "60DDA4F607382C6A00FAB8B3 /* IOStorageFamily */",
        "buildPhases",
        "60284E141517B57C00FDF55B /* ShellScript */",
        "omit non-runtime iconcompiler icon-resource generation",
    ),
    "IOATAPIProtocolTransport": (
        "IOATAPIProtocolTransport.xcodeproj/project.pbxproj",
        "5253CEA70D5AAB640041AE31 /* IOATAPIProtocolTransport */",
        "dependencies",
        "E6816C8F1092356200F524E7 /* PBXTargetDependency */",
        "omit separate ATAPILogger host utility; it is not linked into the KEXT",
    ),
    "IOGraphics": (
        "IOGraphics.xcodeproj/project.pbxproj",
        "A68335730D450E6600307FE3 /* IOGraphicsFamily */",
        "buildPhases",
        "24BED4EE21ED199C00702AAD /* ShellScript */",
        "omit LLDB-only syntax-check and dSYM macro-copy phase",
    ),
}

def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("repository")
    p.add_argument("copy_root", type=Path)
    a = p.parse_args()
    if a.repository not in RULES:
        print(f"No probe adaptation defined for {a.repository}", file=sys.stderr)
        return 2
    rel, target, section, remove, reason = RULES[a.repository]
    if a.repository == "IOPCIFamily":
        count = 0
        for file in a.copy_root.rglob("*"):
            if not file.is_file() or file.suffix.lower() not in {".h", ".hpp", ".c", ".cc", ".cpp"}:
                continue
            try:
                source = file.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue
            revised, hits = re.subn(r",\s*bridgeos\([^)]*\)", "", source)
            if hits:
                file.write_text(revised, encoding="utf-8")
                count += hits
        if count == 0:
            print("Expected BridgeOS availability annotations were not found.", file=sys.stderr)
            return 2
        note = f"IOPCIFamily\tBridgeOS annotations\t{count}\t{reason}\n"
        with (a.copy_root / "DEBXNU_BUILD_PROBE_ADAPTATIONS.tsv").open("a", encoding="utf-8") as f:
            f.write(note)
        print(f"IOPCIFamily: removed {count} BridgeOS-only availability annotations from temporary copy.")
        return 0

    project = a.copy_root / rel
    if not project.is_file():
        print(f"Missing copied Xcode project: {project}", file=sys.stderr)
        return 2
    data = project.read_text(encoding="utf-8")
    marker = target + " = {"
    start = data.find(marker)
    if start < 0:
        print(f"Target marker not found: {target}", file=sys.stderr)
        return 2
    end = data.find("\n\t\t};", start)
    if end < 0:
        print(f"Target block terminator not found: {target}", file=sys.stderr)
        return 2
    block = data[start:end]
    section_start = block.find(section + " = (")
    if section_start < 0:
        print(f"{section} section not found in {target}", file=sys.stderr)
        return 2
    section_end = block.find("\n\t\t\t);", section_start)
    if section_end < 0:
        print(f"{section} section close not found in {target}", file=sys.stderr)
        return 2
    segment = block[section_start:section_end]
    if segment.count(remove) != 1:
        print(f"Expected one occurrence of {remove} in {target}", file=sys.stderr)
        return 2
    pat = re.compile(r"^[^\n]*" + re.escape(remove) + r"[^\n]*\n", re.MULTILINE)
    changed, n = pat.subn("", segment)
    if n != 1:
        print(f"Expected one line removal, got {n}", file=sys.stderr)
        return 2
    revised_block = block[:section_start] + changed + block[section_end:]
    revised = data[:start] + revised_block + data[end:]
    project.write_text(revised, encoding="utf-8")
    with (a.copy_root / "DEBXNU_BUILD_PROBE_ADAPTATIONS.tsv").open("a", encoding="utf-8") as f:
        f.write(f"{a.repository}\t{rel}\t{remove}\t{reason}\n")
    print(f"{a.repository}: {reason}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
