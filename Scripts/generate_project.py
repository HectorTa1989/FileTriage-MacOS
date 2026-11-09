#!/usr/bin/env python3
"""Generate the checked-in Xcode project using only Python's standard library."""
from pathlib import Path
import hashlib
import json
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def uid(name):
    return hashlib.sha256(name.encode()).hexdigest()[:24].upper()


def quote(value):
    return json.dumps(str(value))


def generate():
    objects = {}

    def add(name, body):
        objects[uid(name)] = body
        return uid(name)

    files = sorted((ROOT / "Sources").rglob("*.swift"))
    build_files = []
    groups = {"App": [], "Core": [], "Configuration": []}
    for path in files:
        relative = path.relative_to(ROOT).as_posix()
        ref = add(relative, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(path.name)}; sourceTree = "<group>";')
        build_files.append(add(relative + ":build", f"isa = PBXBuildFile; fileRef = {ref};"))
        groups[path.parent.name].append(ref)
    configuration_resources = []
    for filename, filetype in [
        ("Info.plist", "text.plist.xml"),
        ("FileTriage.entitlements", "text.plist.entitlements"),
        ("FileTriage.storekit", "text"),
        ("PrivacyInfo.xcprivacy", "text.plist.xml"),
    ]:
        reference = add(filename, f'isa = PBXFileReference; lastKnownFileType = {filetype}; path = {quote(filename)}; sourceTree = "<group>";')
        groups["Configuration"].append(reference)
        if filename == "PrivacyInfo.xcprivacy":
            configuration_resources.append(add(filename + ":build", f"isa = PBXBuildFile; fileRef = {reference};"))
    for name, children in groups.items():
        add(name + ":group", f'isa = PBXGroup; children = ({",".join(children)},); path = {quote(name)}; sourceTree = "<group>";')
    add("sources:group", f'isa = PBXGroup; children = ({uid("App:group")},{uid("Core:group")},); path = Sources; sourceTree = "<group>";')
    add("product", 'isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = FileTriage.app; sourceTree = BUILT_PRODUCTS_DIR;')
    add("products", f'isa = PBXGroup; children = ({uid("product")},); name = Products; sourceTree = "<group>";')
    add("assets", 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>";')
    add("assets:build", f'isa = PBXBuildFile; fileRef = {uid("assets")};')
    add("main", f'isa = PBXGroup; children = ({uid("sources:group")},{uid("Configuration:group")},{uid("assets")},{uid("products")},); sourceTree = "<group>";')
    add("sources", f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(build_files)},); runOnlyForDeploymentPostprocessing = 0;')
    add("frameworks", 'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
    resource_files = [uid("assets:build"), *configuration_resources]
    add("resources", f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(resource_files)},); runOnlyForDeploymentPostprocessing = 0;')
    for mode in ["Debug", "Release"]:
        project_settings = {
            "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "SDKROOT": "macosx",
            "MACOSX_DEPLOYMENT_TARGET": "14.0", "SWIFT_VERSION": "5.0",
            "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if mode == "Debug" else "-O",
            "SWIFT_COMPILATION_MODE": "singlefile" if mode == "Debug" else "wholemodule",
            "DEBUG_INFORMATION_FORMAT": "dwarf" if mode == "Debug" else "dwarf-with-dsym",
            "ENABLE_TESTABILITY": "YES" if mode == "Debug" else "NO",
            "ONLY_ACTIVE_ARCH": "YES" if mode == "Debug" else "NO",
        }
        target_settings = {
            "PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.filetriage.app",
            "INFOPLIST_FILE": "Configuration/Info.plist", "GENERATE_INFOPLIST_FILE": "NO",
            "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_ENTITLEMENTS": "Configuration/FileTriage.entitlements",
            "ENABLE_HARDENED_RUNTIME": "YES", "ENABLE_APP_SANDBOX": "YES",
            "ENABLE_USER_SELECTED_FILES": "readwrite", "OTHER_LDFLAGS": "$(inherited) -lsqlite3",
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/../Frameworks",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG" if mode == "Debug" else "",
            "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "0.1.0",
            "COMBINE_HIDPI_IMAGES": "YES",
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        }
        for scope, settings in [("project", project_settings), ("target", target_settings)]:
            body = " ".join(f"{key} = {quote(value)};" for key, value in settings.items())
            add(f"{scope}:{mode}", f'isa = XCBuildConfiguration; buildSettings = {{{body}}}; name = {mode};')
    for scope in ["project", "target"]:
        add(scope + ":config", f'isa = XCConfigurationList; buildConfigurations = ({uid(scope + ":Debug")},{uid(scope + ":Release")},); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    add("target", f'isa = PBXNativeTarget; buildConfigurationList = {uid("target:config")}; buildPhases = ({uid("sources")},{uid("frameworks")},{uid("resources")},); buildRules = (); dependencies = (); name = FileTriage; productName = FileTriage; productReference = {uid("product")}; productType = "com.apple.product-type.application";')
    capabilities = f'TargetAttributes = {{{uid("target")} = {{SystemCapabilities = {{com.apple.InAppPurchase = {{enabled = 1;}};}};}};}};'
    add("project", f'isa = PBXProject; attributes = {{LastSwiftUpdateCheck = 1500; LastUpgradeCheck = 1500; BuildIndependentTargetsInParallel = YES; {capabilities}}}; buildConfigurationList = {uid("project:config")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en,Base,); mainGroup = {uid("main")}; productRefGroup = {uid("products")}; projectDirPath = ""; projectRoot = ""; targets = ({uid("target")},);')
    directory = ROOT / "FileTriage.xcodeproj"
    directory.mkdir(exist_ok=True)
    body = "\n".join(f"\t\t{key} = {{{value}}};" for key, value in sorted(objects.items()))
    (directory / "project.pbxproj").write_text(f'// !$*UTF8*$!\n{{\n\tarchiveVersion = 1;\n\tclasses = {{}};\n\tobjectVersion = 56;\n\tobjects = {{\n{body}\n\t}};\n\trootObject = {uid("project")};\n}}\n', encoding="utf-8")
    scheme = ET.Element("Scheme", LastUpgradeVersion="1500", version="1.3")
    build = ET.SubElement(scheme, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
    entries = ET.SubElement(build, "BuildActionEntries")
    entry = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES", buildForProfiling="YES", buildForArchiving="YES", buildForAnalyzing="YES")

    def reference(parent):
        ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=uid("target"), BuildableName="FileTriage.app", BlueprintName="FileTriage", ReferencedContainer="container:FileTriage.xcodeproj")

    reference(entry)
    ET.SubElement(scheme, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
    launch = ET.SubElement(scheme, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO", ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES", debugServiceExtension="internal", allowLocationSimulation="YES")
    reference(ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"))
    ET.SubElement(launch, "StoreKitConfigurationFileReference", identifier="../../Configuration/FileTriage.storekit")
    profile = ET.SubElement(scheme, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES", savedToolIdentifier="", useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
    reference(ET.SubElement(profile, "BuildableProductRunnable", runnableDebuggingMode="0"))
    ET.SubElement(scheme, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(scheme, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    scheme_path = directory / "xcshareddata" / "xcschemes" / "FileTriage.xcscheme"
    scheme_path.parent.mkdir(parents=True, exist_ok=True)
    ET.indent(scheme)
    ET.ElementTree(scheme).write(scheme_path, encoding="utf-8", xml_declaration=True)
    print(f"Generated Xcode project with {len(files)} Swift files")


if __name__ == "__main__":
    generate()
