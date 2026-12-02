#!/usr/bin/env python3
"""Generate Xcode targets without XcodeGen or third-party dependencies."""
from pathlib import Path
import hashlib
import json
import plistlib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "NDI120.xcodeproj"
OBJECTS = {}

class Ref(str):
    pass

def uid(name):
    return Ref(hashlib.sha1(name.encode()).hexdigest()[:24].upper())

def obj(isa, key, **fields):
    reference = uid(isa + ":" + key)
    OBJECTS[reference] = dict(isa=isa, **fields)
    return reference

def encode(value, depth=0):
    if isinstance(value, Ref):
        return str(value)
    if isinstance(value, dict):
        indent = "\t" * (depth + 1)
        return "{\n" + "".join(indent + json.dumps(str(k)) + " = " + encode(v, depth + 1) + ";\n" for k, v in value.items()) + "\t" * depth + "}"
    if isinstance(value, list):
        return "(" + ", ".join(encode(v, depth) for v in value) + ("," if value else "") + ")"
    if isinstance(value, int):
        return str(value)
    return json.dumps(str(value), ensure_ascii=False)

def write_plist(name, content):
    destination = ROOT / name
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(plistlib.dumps(content, sort_keys=False))

write_plist("Supporting/App-Info.plist", {
    "CFBundleDisplayName": "NDI120", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
    "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "$(PRODUCT_NAME)", "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "1",
    "LSRequiresIPhoneOS": True, "UILaunchScreen": {},
    "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False},
    "NSLocalNetworkUsageDescription": "通过局域网发现 NDI 接收器，并发送屏幕与播放声音。",
    "NSBonjourServices": ["_ndi._tcp"], "NDIAppGroup": "$(NDI_APP_GROUP)",
    "CADisableMinimumFrameDurationOnPhone": True, "UIBackgroundModes": ["screen-capture"],
    "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
    "UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
})
write_plist("Supporting/Broadcast-Info.plist", {
    "CFBundleDisplayName": "NDI120 Broadcast", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
    "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "$(PRODUCT_NAME)", "CFBundlePackageType": "XPC!",
    "CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "1",
    "NSLocalNetworkUsageDescription": "通过 NDI 发送你的屏幕与播放声音。",
    "NSBonjourServices": ["_ndi._tcp"], "NDIAppGroup": "$(NDI_APP_GROUP)",
    "NSExtension": {"NSExtensionPointIdentifier": "com.apple.broadcast-services-upload",
                    "NSExtensionPrincipalClass": "$(PRODUCT_MODULE_NAME).SampleHandler",
                    "RPBroadcastProcessMode": "RPBroadcastProcessModeSampleBuffer"},
})
for name in ("App", "Broadcast"):
    write_plist("Supporting/" + name + ".entitlements", {"com.apple.security.application-groups": ["$(NDI_APP_GROUP)"]})
write_plist("Supporting/PrivacyInfo.xcprivacy", {
    "NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": [],
    "NSPrivacyAccessedAPITypes": [
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategorySystemBootTime", "NSPrivacyAccessedAPITypeReasons": ["35F9.1"]},
    ],
})

local = obj("PBXFileReference", "local", lastKnownFileType="text.xcconfig", path="Config/Local.xcconfig", sourceTree="<group>")
groups, source_files, resource_files = [], {}, {}
filetypes = {".swift": "sourcecode.swift", ".mm": "sourcecode.cpp.objcpp", ".h": "sourcecode.c.h", ".plist": "text.plist.xml", ".entitlements": "text.plist.entitlements", ".xcprivacy": "text.xml"}
for folder in ("App", "Broadcast", "Shared", "Native", "Tests", "Supporting"):
    children = []
    for file in sorted((ROOT / folder).glob("*")):
        if not file.is_file():
            continue
        relative = file.relative_to(ROOT).as_posix()
        reference = obj("PBXFileReference", relative, lastKnownFileType=filetypes.get(file.suffix, "text"), name=file.name, path=relative, sourceTree="<group>")
        children.append(reference)
        if file.suffix in (".swift", ".mm"):
            source_files[relative] = reference
        elif file.suffix == ".xcprivacy":
            resource_files[relative] = reference
    groups.append(obj("PBXGroup", folder, name=folder, children=children, sourceTree="<group>"))
groups.append(obj("PBXGroup", "Config", name="Config", children=[local], sourceTree="<group>"))
project_id = uid("PBXProject:root")
target_ids = {name: uid("PBXNativeTarget:" + name) for name in ("NDI120", "Broadcast", "NDI120Tests")}
products = {}
for name in target_ids:
    extension = ".app" if name == "NDI120" else ".appex" if name == "Broadcast" else ".xctest"
    products[name] = obj("PBXFileReference", "product:" + name, explicitFileType={".app": "wrapper.application", ".appex": "wrapper.app-extension", ".xctest": "wrapper.cfbundle"}[extension], includeInIndex=0, path=name + extension, sourceTree="BUILT_PRODUCTS_DIR")
product_group = obj("PBXGroup", "Products", name="Products", children=list(products.values()), sourceTree="<group>")
main_group = obj("PBXGroup", "main", children=groups + [product_group], sourceTree="<group>")
base_settings = {
    "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "CLANG_CXX_LANGUAGE_STANDARD": "c++17",
    "SWIFT_VERSION": "5.0", "SWIFT_STRICT_CONCURRENCY": "minimal", "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "SDKROOT": "iphoneos", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "TARGETED_DEVICE_FAMILY": "1,2",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": "$(NDI_TEAM_ID)",
    "MARKETING_VERSION": "1.0.0", "CURRENT_PROJECT_VERSION": "1", "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
    "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES", "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
}

def configurations(name, settings, project=False):
    result = []
    for configuration in ("Debug", "Release"):
        build = dict(settings)
        build["DEBUG_INFORMATION_FORMAT"] = "dwarf" if configuration == "Debug" else "dwarf-with-dsym"
        if project:
            build.update({"SWIFT_OPTIMIZATION_LEVEL": "-Onone" if configuration == "Debug" else "-O",
                          "GCC_PREPROCESSOR_DEFINITIONS": ["$(inherited)", "DEBUG=1"] if configuration == "Debug" else ["$(inherited)"],
                          "ENABLE_TESTABILITY": "YES" if configuration == "Debug" else "NO"})
        fields = dict(name=configuration, buildSettings=build)
        if project:
            fields["baseConfigurationReference"] = local
        result.append(obj("XCBuildConfiguration", name + configuration, **fields))
    return obj("XCConfigurationList", name, buildConfigurations=result, defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

project_config = configurations("project", base_settings, project=True)
framework_names = ["Foundation", "CoreMedia", "CoreVideo", "CoreImage", "VideoToolbox", "AudioToolbox", "Accelerate", "Metal", "Security", "SystemConfiguration", "AVFoundation", "Network"]
framework_references = {name: obj("PBXFileReference", name, lastKnownFileType="wrapper.framework", name=name + ".framework", path="System/Library/Frameworks/" + name + ".framework", sourceTree="SDKROOT") for name in framework_names}
framework_group = obj("PBXGroup", "Frameworks", name="Frameworks", children=list(framework_references.values()), sourceTree="<group>")
OBJECTS[main_group]["children"].append(framework_group)
for name in target_ids:
    dependencies, phases = [], []
    is_test = name == "NDI120Tests"
    if not is_test:
        phases.append(obj("PBXShellScriptBuildPhase", name + "SDKCheck", buildActionMask=2147483647,
            files=[], inputPaths=["$(SRCROOT)/Scripts/check_sdk.sh", "$(SRCROOT)/Vendor/NDI/include", "$(SRCROOT)/Vendor/NDI/lib/iPhoneOS"], outputPaths=[],
            runOnlyForDeploymentPostprocessing=0, alwaysOutOfDate=1, shellPath="/bin/sh", shellScript='sh "$SRCROOT/Scripts/check_sdk.sh"\n'))
    folders = ("Tests/",) if is_test else (("App/", "Shared/", "Native/") if name == "NDI120" else ("Broadcast/", "Shared/", "Native/"))
    sources = [obj("PBXBuildFile", name + file, fileRef=ref) for file, ref in source_files.items() if file.startswith(folders)]
    phases.append(obj("PBXSourcesBuildPhase", name, buildActionMask=2147483647, files=sources, runOnlyForDeploymentPostprocessing=0))
    linked = [] if is_test else [obj("PBXBuildFile", name + "framework:" + f, fileRef=r) for f, r in framework_references.items()]
    phases.append(obj("PBXFrameworksBuildPhase", name, buildActionMask=2147483647, files=linked, runOnlyForDeploymentPostprocessing=0))
    resources = [] if is_test else [obj("PBXBuildFile", name + ":privacy", fileRef=resource_files["Supporting/PrivacyInfo.xcprivacy"])]
    phases.append(obj("PBXResourcesBuildPhase", name, buildActionMask=2147483647, files=resources, runOnlyForDeploymentPostprocessing=0))
    dependency_name = "Broadcast" if name == "NDI120" else "NDI120" if is_test else None
    if dependency_name:
        proxy = obj("PBXContainerItemProxy", name, containerPortal=project_id, proxyType=1, remoteGlobalIDString=target_ids[dependency_name], remoteInfo=dependency_name)
        dependencies.append(obj("PBXTargetDependency", name, target=target_ids[dependency_name], targetProxy=proxy))
    if name == "NDI120":
        embed = obj("PBXBuildFile", "embed", fileRef=products["Broadcast"], settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
        phases.append(obj("PBXCopyFilesBuildPhase", "embed", buildActionMask=2147483647, dstPath="", dstSubfolderSpec=13, files=[embed], name="Embed App Extensions", runOnlyForDeploymentPostprocessing=0))
    settings = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_MODULE_NAME": name}
    if is_test:
        settings.update({"PRODUCT_BUNDLE_IDENTIFIER": "$(NDI_BUNDLE_BASE).Tests", "GENERATE_INFOPLIST_FILE": "YES", "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/NDI120.app/NDI120", "BUNDLE_LOADER": "$(TEST_HOST)"})
    else:
        settings.update({
            "PRODUCT_BUNDLE_IDENTIFIER": "$(NDI_BUNDLE_BASE)" + (".Broadcast" if name == "Broadcast" else ""),
            "INFOPLIST_FILE": "Supporting/" + ("App" if name == "NDI120" else "Broadcast") + "-Info.plist",
            "CODE_SIGN_ENTITLEMENTS": "Supporting/" + ("App" if name == "NDI120" else "Broadcast") + ".entitlements",
            "SWIFT_OBJC_BRIDGING_HEADER": "Native/NDI120-Bridging-Header.h",
            "HEADER_SEARCH_PATHS": ["$(inherited)", "$(SRCROOT)/Native", "$(SRCROOT)/Vendor/NDI/include"],
            "LIBRARY_SEARCH_PATHS": ["$(inherited)", "$(SRCROOT)/Vendor/NDI/lib/iPhoneOS"],
            "OTHER_LDFLAGS": "$(inherited) -weak_framework ScreenCaptureKit",
            "OTHER_LDFLAGS[sdk=iphoneos*]": "$(inherited) -weak_framework ScreenCaptureKit -lndi -lc++",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
            "APPLICATION_EXTENSION_API_ONLY": "YES" if name == "Broadcast" else "NO", "SKIP_INSTALL": "YES" if name == "Broadcast" else "NO",
        })
    obj("PBXNativeTarget", name, buildConfigurationList=configurations(name, settings), buildPhases=phases, buildRules=[], dependencies=dependencies,
        name=name, productName=name, productReference=products[name], productType="com.apple.product-type.bundle.unit-test" if is_test else "com.apple.product-type.app-extension" if name == "Broadcast" else "com.apple.product-type.application")
obj("PBXProject", "root", attributes={"BuildIndependentTargetsInParallel": "YES", "LastUpgradeCheck": "2700", "TargetAttributes": {target_ids[n]: {"CreatedOnToolsVersion": "27.0", "SystemCapabilities": {"com.apple.ApplicationGroups.iOS": {"enabled": 1}}} for n in ("NDI120", "Broadcast")}},
    buildConfigurationList=project_config, compatibilityVersion="Xcode 14.0", developmentRegion="zh-Hans", hasScannedForEncodings=0, knownRegions=["en", "Base", "zh-Hans"], mainGroup=main_group, productRefGroup=product_group, projectDirPath="", projectRoot="", targets=list(target_ids.values()))
(ROOT / "Vendor/NDI/include").mkdir(parents=True, exist_ok=True)
(ROOT / "Vendor/NDI/lib/iPhoneOS").mkdir(parents=True, exist_ok=True)
PROJECT.mkdir(exist_ok=True)
(PROJECT / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode({"archiveVersion": 1, "classes": {}, "objectVersion": 56, "objects": OBJECTS, "rootObject": project_id}) + "\n", encoding="utf-8")
scheme = ET.Element("Scheme", LastUpgradeVersion="2700", version="1.7")
build = ET.SubElement(scheme, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
entries = ET.SubElement(build, "BuildActionEntries")
def buildable(parent, name):
    return ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=str(target_ids[name]), BuildableName=name + (".app" if name == "NDI120" else ".xctest"), BlueprintName=name, ReferencedContainer="container:NDI120.xcodeproj")
entry = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES", buildForProfiling="YES", buildForArchiving="YES", buildForAnalyzing="YES")
buildable(entry, "NDI120")
test = ET.SubElement(scheme, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
buildable(ET.SubElement(ET.SubElement(test, "Testables"), "TestableReference", skipped="NO"), "NDI120Tests")
launch = ET.SubElement(scheme, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO", ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES", allowLocationSimulation="YES")
buildable(ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"), "NDI120")
profile = ET.SubElement(scheme, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES", savedToolIdentifier="", useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
buildable(ET.SubElement(profile, "BuildableProductRunnable", runnableDebuggingMode="0"), "NDI120")
ET.SubElement(scheme, "AnalyzeAction", buildConfiguration="Debug")
ET.SubElement(scheme, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
scheme_folder = PROJECT / "xcshareddata/xcschemes"
scheme_folder.mkdir(parents=True, exist_ok=True)
ET.indent(scheme)
ET.ElementTree(scheme).write(scheme_folder / "NDI120.xcscheme", encoding="utf-8", xml_declaration=True)
print("Generated:", PROJECT)
