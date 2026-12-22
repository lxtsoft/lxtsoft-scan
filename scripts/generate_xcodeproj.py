#!/usr/bin/env python3
"""Generate LXTsoftScan.xcodeproj (project.pbxproj + shared scheme).

Uses deterministic 24-hex object IDs derived from MD5 labels so the project
file is reproducible. Scans the LXTsoftScan source tree for .swift files and
the Assets.xcassets catalog. Requires only the Python standard library.

Usage:
    python scripts/generate_xcodeproj.py
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_DIR = os.path.join(ROOT, "LXTsoftScan")
PROJECT_DIR = os.path.join(ROOT, "LXTsoftScan.xcodeproj")
PRODUCT_NAME = "LXTsoftScan"
BUNDLE_ID = "com.lxtsoft.scan"
DEPLOYMENT_TARGET = "15.0"


def oid(label):
    return hashlib.md5(label.encode("utf-8")).hexdigest()[:24].upper()


def quote(s):
    if s and all(c.isalnum() or c in "._/" for c in s):
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


# Group hierarchy: relative path under LXTsoftScan/ -> group children.
GROUP_ORDER = [
    "App",
    "Converters",
    "Models",
    "Resources",
    "Services",
    "Views",
]
VIEW_SUBGROUPS = ["Components", "Convert", "Enhance", "Files", "Home", "PDF", "Scan"]


def collect_swift(groups):
    """Return {group_path: [absolute file paths]} for swift files."""
    result = {}
    for rel_group in groups:
        folder = os.path.join(SRC_DIR, *rel_group.split("/"))
        if not os.path.isdir(folder):
            continue
        files = []
        for name in sorted(os.listdir(folder)):
            full = os.path.join(folder, name)
            if os.path.isfile(full) and name.endswith(".swift"):
                files.append(full)
        if files:
            result[rel_group] = files
    return result


def main():
    os.makedirs(PROJECT_DIR, exist_ok=True)

    toplevel_groups = list(GROUP_ORDER)
    view_groups = ["Views/" + g for g in VIEW_SUBGROUPS]
    swift_groups = collect_swift(toplevel_groups + view_groups)
    if not swift_groups:
        raise SystemExit("No Swift files found under " + SRC_DIR)

    asset_path = os.path.join(SRC_DIR, "Resources", "Assets.xcassets")
    plist_path = os.path.join(SRC_DIR, "Resources", "Info.plist")
    if not os.path.isdir(asset_path):
        raise SystemExit("Assets.xcassets not found: " + asset_path)
    if not os.path.isfile(plist_path):
        raise SystemExit("Info.plist not found: " + plist_path)

    # Stable IDs
    PROJECT_ID = oid("project")
    TARGET_ID = oid("target")
    PRODUCT_REF = oid("product-ref")
    MAIN_GROUP = oid("group:<main>")
    PRODUCTS_GROUP = oid("group:Products")
    SRC_GROUP = oid("group:LXTsoftScan")
    ASSET_REF = oid("fileref:Resources/Assets.xcassets")
    PLIST_REF = oid("fileref:Resources/Info.plist")
    ASSET_BUILD = oid("buildfile:Resources/Assets.xcassets")
    SOURCES_PHASE = oid("phase:sources")
    FRAMEWORKS_PHASE = oid("phase:frameworks")
    RESOURCES_PHASE = oid("phase:resources")
    PROJECT_DEBUG = oid("config:project:Debug")
    PROJECT_RELEASE = oid("config:project:Release")
    TARGET_DEBUG = oid("config:target:Debug")
    TARGET_RELEASE = oid("config:target:Release")
    PROJECT_CONFLIST = oid("conflist:project")
    TARGET_CONFLIST = oid("conflist:target")

    def group_id(rel):
        return oid("group:" + rel)

    def fileref_id(rel_file):
        return oid("fileref:" + rel_file)

    def buildfile_id(rel_file):
        return oid("buildfile:" + rel_file)

    # Collect all swift files with their group-relative path.
    all_swift = []  # (rel_under_src, rel_under_group, group_rel)
    for group_rel in sorted(swift_groups.keys()):
        for full in swift_groups[group_rel]:
            name = os.path.basename(full)
            rel_under_src = (group_rel + "/" + name) if group_rel else name
            all_swift.append((rel_under_src, name, group_rel))
    all_swift.sort(key=lambda x: x[0])

    lines = []
    add = lines.append

    add("// !$*UTF8*$!")
    add("{")
    add("\tarchiveVersion = 1;")
    add("\tclasses = {")
    add("\t};")
    add("\tobjectVersion = 55;")
    add("\tobjects = {")
    add("")

    # PBXBuildFile
    add("/* Begin PBXBuildFile section */")
    for rel_src, name, _ in all_swift:
        add("\t\t{} /* {} in Sources */ = {{isa = PBXBuildFile; fileRef = {} /* {} */; }};".format(
            buildfile_id(rel_src), name, fileref_id(rel_src), name))
    add("\t\t{} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {} /* Assets.xcassets */; }};".format(
        ASSET_BUILD, ASSET_REF))
    add("/* End PBXBuildFile section */")
    add("")

    # PBXFileReference
    add("/* Begin PBXFileReference section */")
    for rel_src, name, _ in all_swift:
        add("\t\t{} /* {} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {}; sourceTree = \"<group>\"; }};".format(
            fileref_id(rel_src), name, quote(name)))
    add("\t\t{} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};".format(ASSET_REF))
    add("\t\t{} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};".format(PLIST_REF))
    add("\t\t{} /* {}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {}.app; sourceTree = BUILT_PRODUCTS_DIR; }};".format(
        PRODUCT_REF, PRODUCT_NAME, PRODUCT_NAME))
    add("/* End PBXFileReference section */")
    add("")

    # PBXFrameworksBuildPhase
    add("/* Begin PBXFrameworksBuildPhase section */")
    add("\t\t{} /* Frameworks */ = {{".format(FRAMEWORKS_PHASE))
    add("\t\t\tisa = PBXFrameworksBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXFrameworksBuildPhase section */")
    add("")

    # PBXGroup
    add("/* Begin PBXGroup section */")
    # main group
    add("\t\t{} = {{".format(MAIN_GROUP))
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add("\t\t\t\t{} /* {} */,".format(SRC_GROUP, PRODUCT_NAME))
    add("\t\t\t\t{} /* Products */,".format(PRODUCTS_GROUP))
    add("\t\t\t);")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")
    # Products group
    add("\t\t{} /* Products */ = {{".format(PRODUCTS_GROUP))
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add("\t\t\t\t{} /* {}.app */,".format(PRODUCT_REF, PRODUCT_NAME))
    add("\t\t\t);")
    add("\t\t\tname = Products;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")
    # Source group
    add("\t\t{} /* {} */ = {{".format(SRC_GROUP, PRODUCT_NAME))
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    for g in toplevel_groups:
        gid = group_id(g)
        add("\t\t\t\t{} /* {} */,".format(gid, g))
    add("\t\t\t);")
    add("\t\t\tpath = {};".format(PRODUCT_NAME))
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")
    # Top-level groups
    for g in toplevel_groups:
        rel_folder = os.path.join(SRC_DIR, g)
        children = []
        if g == "Resources":
            children.append((ASSET_REF, "Assets.xcassets"))
            children.append((PLIST_REF, "Info.plist"))
        if g == "Views":
            for sub in VIEW_SUBGROUPS:
                children.append((group_id("Views/" + sub), sub))
        for f in swift_groups.get(g, []):
            name = os.path.basename(f)
            rel_src = g + "/" + name
            children.append((fileref_id(rel_src), name))
        add("\t\t{} /* {} */ = {{".format(group_id(g), g))
        add("\t\t\tisa = PBXGroup;")
        add("\t\t\tchildren = (")
        for cid, cname in children:
            add("\t\t\t\t{} /* {} */,".format(cid, cname))
        add("\t\t\t);")
        add("\t\t\tpath = {};".format(g))
        add("\t\t\tsourceTree = \"<group>\";")
        add("\t\t};")
    # Views subgroups
    for sub in VIEW_SUBGROUPS:
        rel = "Views/" + sub
        children = []
        for f in swift_groups.get(rel, []):
            name = os.path.basename(f)
            rel_src = rel + "/" + name
            children.append((fileref_id(rel_src), name))
        if not children:
            continue
        add("\t\t{} /* {} */ = {{".format(group_id(rel), sub))
        add("\t\t\tisa = PBXGroup;")
        add("\t\t\tchildren = (")
        for cid, cname in children:
            add("\t\t\t\t{} /* {} */,".format(cid, cname))
        add("\t\t\t);")
        add("\t\t\tpath = {};".format(sub))
        add("\t\t\tsourceTree = \"<group>\";")
        add("\t\t};")
    add("/* End PBXGroup section */")
    add("")

    # PBXNativeTarget
    add("/* Begin PBXNativeTarget section */")
    add("\t\t{} /* {} */ = {{".format(TARGET_ID, PRODUCT_NAME))
    add("\t\t\tisa = PBXNativeTarget;")
    add("\t\t\tbuildConfigurationList = {} /* Build configuration list for PBXNativeTarget \"{}\" */;".format(TARGET_CONFLIST, PRODUCT_NAME))
    add("\t\t\tbuildPhases = (")
    add("\t\t\t\t{} /* Sources */,".format(SOURCES_PHASE))
    add("\t\t\t\t{} /* Frameworks */,".format(FRAMEWORKS_PHASE))
    add("\t\t\t\t{} /* Resources */,".format(RESOURCES_PHASE))
    add("\t\t\t);")
    add("\t\t\tbuildRules = (")
    add("\t\t\t);")
    add("\t\t\tdependencies = (")
    add("\t\t\t);")
    add("\t\t\tname = {};".format(PRODUCT_NAME))
    add("\t\t\tproductName = {};".format(PRODUCT_NAME))
    add("\t\t\tproductReference = {} /* {}.app */;".format(PRODUCT_REF, PRODUCT_NAME))
    add("\t\t\tproductType = \"com.apple.product-type.application\";")
    add("\t\t};")
    add("/* End PBXNativeTarget section */")
    add("")

    # PBXProject
    add("/* Begin PBXProject section */")
    add("\t\t{} /* Project object */ = {{".format(PROJECT_ID))
    add("\t\t\tisa = PBXProject;")
    add("\t\t\tattributes = {")
    add("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    add("\t\t\t\tLastSwiftUpdateCheck = 1300;")
    add("\t\t\t\tLastUpgradeCheck = 1300;")
    add("\t\t\t\tTargetAttributes = {")
    add("\t\t\t\t\t{} = {{".format(TARGET_ID))
    add("\t\t\t\t\t\tCreatedOnToolsVersion = 13.0;")
    add("\t\t\t\t\t};")
    add("\t\t\t\t};")
    add("\t\t\t};")
    add("\t\t\tbuildConfigurationList = {} /* Build configuration list for PBXProject \"{}\" */;".format(PROJECT_CONFLIST, PRODUCT_NAME))
    add("\t\t\tcompatibilityVersion = \"Xcode 13.0\";")
    add("\t\t\tdevelopmentRegion = \"zh-Hans\";")
    add("\t\t\thasScannedForEncodings = 0;")
    add("\t\t\tknownRegions = (")
    add("\t\t\t\t\"zh-Hans\",")
    add("\t\t\t\ten,")
    add("\t\t\t\tBase,")
    add("\t\t\t);")
    add("\t\t\tmainGroup = {};".format(MAIN_GROUP))
    add("\t\t\tproductRefGroup = {} /* Products */;".format(PRODUCTS_GROUP))
    add("\t\t\tprojectDirPath = \"\";")
    add("\t\t\tprojectRoot = \"\";")
    add("\t\t\ttargets = (")
    add("\t\t\t\t{} /* {} */,".format(TARGET_ID, PRODUCT_NAME))
    add("\t\t\t);")
    add("\t\t};")
    add("/* End PBXProject section */")
    add("")

    # PBXResourcesBuildPhase
    add("/* Begin PBXResourcesBuildPhase section */")
    add("\t\t{} /* Resources */ = {{".format(RESOURCES_PHASE))
    add("\t\t\tisa = PBXResourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    add("\t\t\t\t{} /* Assets.xcassets in Resources */,".format(ASSET_BUILD))
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXResourcesBuildPhase section */")
    add("")

    # PBXSourcesBuildPhase
    add("/* Begin PBXSourcesBuildPhase section */")
    add("\t\t{} /* Sources */ = {{".format(SOURCES_PHASE))
    add("\t\t\tisa = PBXSourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    for rel_src, name, _ in all_swift:
        add("\t\t\t\t{} /* {} in Sources */,".format(buildfile_id(rel_src), name))
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXSourcesBuildPhase section */")
    add("")

    project_common = [
        "ALWAYS_SEARCH_USER_PATHS = NO;",
        "CLANG_ANALYZER_NONNULL = YES;",
        "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION = YES_AGGRESSIVE;",
        "CLANG_CXX_LANGUAGE_STANDARD = \"gnu++17\";",
        "CLANG_ENABLE_MODULES = YES;",
        "CLANG_ENABLE_OBJC_ARC = YES;",
        "CLANG_ENABLE_OBJC_WEAK = YES;",
        "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING = YES;",
        "CLANG_WARN_BOOL_CONVERSION = YES;",
        "CLANG_WARN_COMMA = YES;",
        "CLANG_WARN_CONSTANT_CONVERSION = YES;",
        "CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS = YES;",
        "CLANG_WARN_DIRECT_OBJC_ISA_USAGE = YES_ERROR;",
        "CLANG_WARN_DOCUMENTATION_COMMENTS = YES;",
        "CLANG_WARN_EMPTY_BODY = YES;",
        "CLANG_WARN_ENUM_CONVERSION = YES;",
        "CLANG_WARN_INFINITE_RECURSION = YES;",
        "CLANG_WARN_INT_CONVERSION = YES;",
        "CLANG_WARN_NON_LITERAL_NULL_CONVERSION = YES;",
        "CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF = YES;",
        "CLANG_WARN_OBJC_LITERAL_CONVERSION = YES;",
        "CLANG_WARN_OBJC_ROOT_CLASS = YES_ERROR;",
        "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER = YES;",
        "CLANG_WARN_RANGE_LOOP_ANALYSIS = YES;",
        "CLANG_WARN_STRICT_PROTOTYPES = YES;",
        "CLANG_WARN_SUSPICIOUS_MOVE = YES;",
        "CLANG_WARN_UNGUARDED_AVAILABILITY = YES_AGGRESSIVE;",
        "CLANG_WARN_UNREACHABLE_CODE = YES;",
        "CLANG_WARN__DUPLICATE_METHOD_MATCH = YES;",
        "COPY_PHASE_STRIP = NO;",
        "ENABLE_STRICT_OBJC_MSGSEND = YES;",
        "GCC_C_LANGUAGE_STANDARD = gnu11;",
        "GCC_NO_COMMON_BLOCKS = YES;",
        "GCC_WARN_64_TO_32_BIT_CONVERSION = YES;",
        "GCC_WARN_ABOUT_RETURN_TYPE = YES_ERROR;",
        "GCC_WARN_UNDECLARED_SELECTOR = YES;",
        "GCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;",
        "GCC_WARN_UNUSED_FUNCTION = YES;",
        "GCC_WARN_UNUSED_VARIABLE = YES;",
        "IPHONEOS_DEPLOYMENT_TARGET = {};".format(DEPLOYMENT_TARGET),
        "MTL_FAST_MATH = YES;",
        "SDKROOT = iphoneos;",
        "SUPPORTED_PLATFORMS = \"iphoneos iphonesimulator\";",
        "SUPPORTS_MACCATALYST = NO;",
    ]
    project_debug = project_common + [
        "DEBUG_INFORMATION_FORMAT = dwarf;",
        "ENABLE_TESTABILITY = YES;",
        "GCC_DYNAMIC_NO_PIC = NO;",
        "GCC_OPTIMIZATION_LEVEL = 0;",
        "GCC_PREPROCESSOR_DEFINITIONS = (",
        "\t\t\t\t\t\"DEBUG=1\",",
        "\t\t\t\t\t\"$(inherited)\",",
        "\t\t\t\t);",
        "MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;",
        "ONLY_ACTIVE_ARCH = YES;",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;",
        "SWIFT_OPTIMIZATION_LEVEL = \"-Onone\";",
    ]
    project_release = project_common + [
        "DEBUG_INFORMATION_FORMAT = \"dwarf-with-dsym\";",
        "ENABLE_NS_ASSERTIONS = NO;",
        "MTL_ENABLE_DEBUG_INFO = NO;",
        "SWIFT_COMPILATION_MODE = wholemodule;",
        "SWIFT_OPTIMIZATION_LEVEL = \"-O\";",
        "VALIDATE_PRODUCT = YES;",
    ]
    target_settings = [
        "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;",
        "CODE_SIGN_STYLE = Automatic;",
        "CURRENT_PROJECT_VERSION = 1;",
        "DEVELOPMENT_TEAM = \"\";",
        "GENERATE_INFOPLIST_FILE = NO;",
        "INFOPLIST_FILE = {}/Resources/Info.plist;".format(PRODUCT_NAME),
        "IPHONEOS_DEPLOYMENT_TARGET = {};".format(DEPLOYMENT_TARGET),
        "LD_RUNPATH_SEARCH_PATHS = (",
        "\t\t\t\t\t\"$(inherited)\",",
        "\t\t\t\t\t\"@executable_path/Frameworks\",",
        "\t\t\t\t);",
        "MARKETING_VERSION = 1.0.0;",
        "PRODUCT_BUNDLE_IDENTIFIER = {};".format(BUNDLE_ID),
        "PRODUCT_NAME = \"$(TARGET_NAME)\";",
        "SWIFT_VERSION = 5.0;",
        "TARGETED_DEVICE_FAMILY = 1;",
    ]

    def emit_config(cid, name, settings):
        add("\t\t{} /* {} */ = {{".format(cid, name))
        add("\t\t\tisa = XCBuildConfiguration;")
        add("\t\t\tbuildSettings = {")
        for s in settings:
            add("\t\t\t\t" + s)
        add("\t\t\t};")
        add("\t\t\tname = {};".format(name))
        add("\t\t};")

    # XCBuildConfiguration
    add("/* Begin XCBuildConfiguration section */")
    emit_config(PROJECT_DEBUG, "Debug", project_debug)
    emit_config(PROJECT_RELEASE, "Release", project_release)
    emit_config(TARGET_DEBUG, "Debug", target_settings)
    emit_config(TARGET_RELEASE, "Release", target_settings)
    add("/* End XCBuildConfiguration section */")
    add("")

    # XCConfigurationList
    add("/* Begin XCConfigurationList section */")
    add("\t\t{} /* Build configuration list for PBXProject \"{}\" */ = {{".format(PROJECT_CONFLIST, PRODUCT_NAME))
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add("\t\t\t\t{} /* Debug */,".format(PROJECT_DEBUG))
    add("\t\t\t\t{} /* Release */,".format(PROJECT_RELEASE))
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add("\t\t{} /* Build configuration list for PBXNativeTarget \"{}\" */ = {{".format(TARGET_CONFLIST, PRODUCT_NAME))
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add("\t\t\t\t{} /* Debug */,".format(TARGET_DEBUG))
    add("\t\t\t\t{} /* Release */,".format(TARGET_RELEASE))
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add("/* End XCConfigurationList section */")
    add("\t};")
    add("\trootObject = {} /* Project object */;".format(PROJECT_ID))
    add("}")
    add("")

    pbxproj_path = os.path.join(PROJECT_DIR, "project.pbxproj")
    with open(pbxproj_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))

    # Shared scheme
    scheme_dir = os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)
    ref_attrs = (
        'BuildableIdentifier = "primary" BlueprintIdentifier = "{}" '
        'BuildableName = "{}.app" BlueprintName = "{}" '
        'ReferencedContainer = "container:{}.xcodeproj"'.format(
            TARGET_ID, PRODUCT_NAME, PRODUCT_NAME, PRODUCT_NAME)
    )
    scheme = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1300"
   version = "1.3">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               {ref}>
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            {ref}>
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            {ref}>
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
""".format(ref=ref_attrs)
    scheme_path = os.path.join(scheme_dir, PRODUCT_NAME + ".xcscheme")
    with open(scheme_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(scheme)

    print("Swift files: {}".format(len(all_swift)))
    for rel_src, name, _ in all_swift:
        print("  " + rel_src)
    print("wrote:", pbxproj_path)
    print("wrote:", scheme_path)


if __name__ == "__main__":
    main()
