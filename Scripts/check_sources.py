#!/usr/bin/env python3
"""Portable structural checks; not a replacement for the Swift compiler or XCTest."""
from pathlib import Path
import json
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
for parser_path in [ROOT.parent / ".build-tools", ROOT / ".build-tools"]:
    if parser_path.is_dir():
        sys.path.insert(0, str(parser_path))
failures = []
project = (ROOT / "FileTriage.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
sources = sorted((ROOT / "Sources").rglob("*.swift"))
for source in sources:
    if f'path = "{source.name}";' not in project:
        failures.append(f"Missing Xcode source: {source}")
configuration = ROOT / "Configuration"
for path in configuration.iterdir():
    if path.suffix not in {".plist", ".entitlements", ".xcprivacy"}:
        continue
    with path.open("rb") as handle:
        plistlib.load(handle)
scheme = ET.parse(ROOT / "FileTriage.xcodeproj/xcshareddata/xcschemes/FileTriage.xcscheme")
storekit = json.loads((configuration / "FileTriage.storekit").read_text(encoding="utf-8"))
info = plistlib.loads((configuration / "Info.plist").read_bytes())
product_id = info.get("FileTriageProProductID")
products = [(product["productID"], product["type"]) for product in storekit["products"]]
if not product_id or products != [(product_id, "NonConsumable")] or storekit["subscriptionGroups"] or storekit["nonRenewingSubscriptions"]:
    failures.append("StoreKit fixture must contain only the configured non-consumable Pro product")
privacy = plistlib.loads((configuration / "PrivacyInfo.xcprivacy").read_bytes())
expected_privacy_apis = [{
    "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryFileTimestamp",
    "NSPrivacyAccessedAPITypeReasons": ["3B52.1"],
}, {
    "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
    "NSPrivacyAccessedAPITypeReasons": ["CA92.1"],
}]
if privacy.get("NSPrivacyTracking") is not False or privacy.get("NSPrivacyCollectedDataTypes") != [] or privacy.get("NSPrivacyAccessedAPITypes") != expected_privacy_apis:
    failures.append("Privacy manifest must declare only the user-selected file timestamp and app-local UserDefaults reasons, with no collected data or tracking")
privacy_reference = re.search(r'^\s*([A-F0-9]{24}) = \{isa = PBXFileReference;[^\n]*path = "PrivacyInfo\.xcprivacy";', project, re.M)
privacy_build = re.search(r'^\s*([A-F0-9]{24}) = \{isa = PBXBuildFile; fileRef = ' + (privacy_reference.group(1) if privacy_reference else "MISSING") + ';', project, re.M)
resources = re.search(r'isa = PBXResourcesBuildPhase;[^\n]*files = \(([^)]*)\)', project)
if not privacy_reference or not privacy_build or not resources or privacy_build.group(1) not in resources.group(1):
    failures.append("Privacy manifest must be included in the app target resources")
references_in_scheme = scheme.findall("./LaunchAction/StoreKitConfigurationFileReference")
if [ref.get("identifier") for ref in references_in_scheme] != ["../../Configuration/FileTriage.storekit"]:
    failures.append("The Run action must point to the local StoreKit fixture")
definitions = set(re.findall(r"^\s*([A-F0-9]{24}) = ", project, re.M))
references = set(re.findall(r"\b[A-F0-9]{24}\b", project))
if references != definitions:
    failures.append(f"Dangling project references: {references - definitions}")
try:
    import tree_sitter
    import tree_sitter_swift
except ImportError:
    print("Swift syntax parsing skipped: install tree-sitter and tree-sitter-swift to enable it.")
else:
    parser = tree_sitter.Parser(tree_sitter.Language(tree_sitter_swift.language()))
    swift_files = sources + sorted((ROOT / "Tests").glob("*.swift")) + [ROOT / "Package.swift"]
    for path in swift_files:
        data = path.read_bytes()
        tree = parser.parse(data)
        stack = [tree.root_node]
        while stack:
            node = stack.pop()
            if node.type == "ERROR" or node.is_missing:
                failures.append(f"Swift syntax: {path.relative_to(ROOT)}:{node.start_point.row + 1}:{node.start_point.column + 1} {node.type} {data[node.start_byte:node.end_byte][:120]!r}")
            stack.extend(reversed(node.children))
    print(f"Parsed {len(swift_files)} Swift files (syntax only, no type checking)")
if failures:
    print("\n".join(failures))
    sys.exit(1)
print(f"Project references, {len(sources)} source memberships, scheme XML, plists, and StoreKit configuration passed")
