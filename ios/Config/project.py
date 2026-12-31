#!/usr/bin/env python3
"""Writes Tick.xcodeproj/project.pbxproj: three apps (Tick, Tape, Tank), each with its widgets.
Folders are synced: to add a file, just create it in the right folder. Run this again only when
a target, a setting or a version changes:  python3 Config/project.py"""
import hashlib, os
VERSION, BUILD = "1.0.0", "1"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def uid(*p): return hashlib.md5("/".join(p).encode()).hexdigest()[:24].upper()
def q(v):
    s = str(v)
    return s if s and all(c.isalnum() or c in "._/" for c in s) else '"' + s.replace('"', '\\"') + '"'

APPS = [
    dict(name="Tick", id="tick", plist={
        "NSSupportsLiveActivities": "YES",
        "NSLocationWhenInUseUsageDescription": "Shows friends you share with when you’re at the stop, on the bus or at school.",
        "NSLocationAlwaysAndWhenInUseUsageDescription": "So friends see you’re on the bus without you opening the app. Only on school days, only around your trip.",
        "NSMotionUsageDescription": "Tells riding apart from standing at the stop.",
    }, speech=False),
    dict(name="Tape", id="tape", plist={
        "NSSupportsLiveActivities": "YES",
        "NSMicrophoneUsageDescription": "Records your lessons. The sound stays on this phone.",
    }, speech=True),
    dict(name="Tank", id="tank", plist={
        "NSSupportsLiveActivities": "YES",
        "NSCameraUsageDescription": "Looks at your plate, or reads a barcode, to work out what’s in your food.",
    }, speech=False),
]
# Kit = every app and widget. TickBoth = Tick and its widgets, and so on.
FOLDERS = ["Kit"] + [f for a in APPS for f in (a["name"], a["name"] + "Both", a["name"] + "Widget")]
VENDOR = [("sherpa-onnx.xcframework", "Vendor/sherpa-onnx.xcframework"), ("onnxruntime.xcframework", "Vendor/onnxruntime.xcframework")]

sec = {}
def add(kind, key, name, body): sec.setdefault(kind, []).append(f"\t\t{key} /* {name} */ = {body};\n")
def obj(isa, **kw):
    out = "{\n\t\t\tisa = " + isa + ";\n"
    for k, v in kw.items():
        if isinstance(v, list): out += f"\t\t\t{k} = (\n" + "".join(f"\t\t\t\t{x},\n" for x in v) + "\t\t\t);\n"
        elif isinstance(v, dict): out += f"\t\t\t{k} = {{\n" + "".join(f"\t\t\t\t{a} = {q(b)};\n" for a, b in v.items()) + "\t\t\t};\n"
        else: out += f"\t\t\t{k} = {v};\n"
    return out + "\t\t}"

for f in FOLDERS:
    add("PBXFileSystemSynchronizedRootGroup", uid("folder", f), f, obj("PBXFileSystemSynchronizedRootGroup", path=q(f), sourceTree='"<group>"'))
for n, p in VENDOR:
    add("PBXFileReference", uid("file", n), n, obj("PBXFileReference", lastKnownFileType="wrapper.xcframework", path=q(p), sourceTree='"<group>"'))

products, targets, tattr = [], [], []
def configs(key, name, settings):
    ids = []
    for c in ("Debug", "Release"):
        i = uid("cfg", key, c); ids.append(f"{i} /* {c} */")
        add("XCBuildConfiguration", i, c, obj("XCBuildConfiguration", buildSettings=settings(c), name=c))
    l = uid("cfgs", key)
    add("XCConfigurationList", l, f"Build configuration list for {name}", obj("XCConfigurationList", buildConfigurations=ids, defaultConfigurationIsVisible=0, defaultConfigurationName="Release"))
    return l

def target(name, bundle, folders, kind, extra, deps=(), embed=None, speech=False):
    t = uid("target", name); ext = "appex" if kind == "ext" else "app"
    prod = uid("product", name)
    add("PBXFileReference", prod, f"{name}.{ext}", obj("PBXFileReference", explicitFileType='"wrapper.app-extension"' if kind == "ext" else "wrapper.application", includeInIndex=0, path=q(f"{name}.{ext}"), sourceTree="BUILT_PRODUCTS_DIR"))
    products.append(f"{prod} /* {name}.{ext} */")
    phases = []
    for ph, isa in (("Sources", "PBXSourcesBuildPhase"), ("Frameworks", "PBXFrameworksBuildPhase"), ("Resources", "PBXResourcesBuildPhase")):
        i = uid("phase", name, ph); files = []
        if ph == "Frameworks" and speech:
            for n, _ in VENDOR:
                b = uid("build", name, n); files.append(f"{b} /* {n} */")
                add("PBXBuildFile", b, f"{n} in Frameworks", f"{{isa = PBXBuildFile; fileRef = {uid('file', n)} /* {n} */; }}")
        add(isa, i, ph, obj(isa, buildActionMask=2147483647, files=files, runOnlyForDeploymentPostprocessing=0))
        phases.append(f"{i} /* {ph} */")
    dl = []
    for d in deps:
        px, td, bf, em = uid("proxy", name, d), uid("dep", name, d), uid("embedfile", name, d), uid("phase", name, "Embed")
        add("PBXContainerItemProxy", px, "PBXContainerItemProxy", obj("PBXContainerItemProxy", containerPortal=f"{uid('project')} /* Project object */", proxyType=1, remoteGlobalIDString=uid("target", d), remoteInfo=q(d)))
        add("PBXTargetDependency", td, "PBXTargetDependency", obj("PBXTargetDependency", target=f"{uid('target', d)} /* {d} */", targetProxy=f"{px} /* PBXContainerItemProxy */"))
        add("PBXBuildFile", bf, f"{d}.appex in Embed", f"{{isa = PBXBuildFile; fileRef = {uid('product', d)} /* {d}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }}")
        add("PBXCopyFilesBuildPhase", em, "Embed Foundation Extensions", obj("PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath='""', dstSubfolderSpec=13, files=[f"{bf} /* {d}.appex in Embed */"], name='"Embed Foundation Extensions"', runOnlyForDeploymentPostprocessing=0))
        phases.append(f"{em} /* Embed Foundation Extensions */"); dl.append(f"{td} /* PBXTargetDependency */")
    base = {"CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": BUILD, "DEVELOPMENT_TEAM": "", "GENERATE_INFOPLIST_FILE": "YES",
            "MARKETING_VERSION": VERSION, "PRODUCT_BUNDLE_IDENTIFIER": bundle, "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_EMIT_LOC_STRINGS": "YES", "TARGETED_DEVICE_FAMILY": 1,
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks" + (" @executable_path/../../Frameworks" if kind == "ext" else "")}
    base.update(extra)
    cl = configs(name, f'PBXNativeTarget "{name}"', lambda c: base)
    add("PBXNativeTarget", t, name, obj("PBXNativeTarget", buildConfigurationList=f"{cl} /* configs */", buildPhases=phases, buildRules=[], dependencies=dl,
        fileSystemSynchronizedGroups=[f"{uid('folder', f)} /* {f} */" for f in folders], name=q(name), packageProductDependencies=[], productName=q(name), productReference=f"{prod} /* {name}.{ext} */",
        productType='"com.apple.product-type.app-extension"' if kind == "ext" else '"com.apple.product-type.application"'))
    targets.append(f"{t} /* {name} */"); tattr.append(t)

for a in APPS:
    n, i, w = a["name"], "io.github.rrgehbsb." + a["id"], a["name"] + "Widget"
    ex = {"ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements", "ENABLE_PREVIEWS": "YES",
          "INFOPLIST_FILE": f"Config/{n}-Info.plist", "INFOPLIST_KEY_CFBundleDisplayName": n, "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
          "INFOPLIST_KEY_UILaunchScreen_Generation": "YES", "INFOPLIST_KEY_UIUserInterfaceStyle": "Dark", "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait"}
    ex.update({"INFOPLIST_KEY_" + k: v for k, v in a["plist"].items()})
    if a["speech"]: ex["OTHER_LDFLAGS"] = "$(inherited) -lc++"
    target(n, i, ["Kit", n + "Both", n], "app", ex, deps=[w + "Extension"], speech=a["speech"])
    target(w + "Extension", i + ".widget", ["Kit", n + "Both", w], "ext", {"CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements", "INFOPLIST_FILE": "Config/Widget-Info.plist", "INFOPLIST_KEY_CFBundleDisplayName": n, "SKIP_INSTALL": "YES"})

common = {"ALWAYS_SEARCH_USER_PATHS": "NO", "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "YES", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "COPY_PHASE_STRIP": "NO",
          "ENABLE_STRICT_OBJC_MSGSEND": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0"}
def proj(c):
    d = dict(common)
    d.update({"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": 0, "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE", "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"} if c == "Debug" else
             {"DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO", "MTL_ENABLE_DEBUG_INFO": "NO", "SWIFT_COMPILATION_MODE": "wholemodule", "SWIFT_OPTIMIZATION_LEVEL": "-O", "VALIDATE_PRODUCT": "YES"})
    return d
pc = configs("project", 'PBXProject "Tick"', proj)
g, pg = uid("group"), uid("products")
add("PBXGroup", g, "Main", obj("PBXGroup", children=[f"{uid('folder', f)} /* {f} */" for f in FOLDERS] + [f"{uid('file', n)} /* {n} */" for n, _ in VENDOR] + [f"{pg} /* Products */"], sourceTree='"<group>"'))
add("PBXGroup", pg, "Products", obj("PBXGroup", children=products, name="Products", sourceTree='"<group>"'))
attrs = "{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n\t\t\t\tLastSwiftUpdateCheck = 2720;\n\t\t\t\tLastUpgradeCheck = 2720;\n\t\t\t\tTargetAttributes = {\n" + "".join(f"\t\t\t\t\t{t} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 27.2;\n\t\t\t\t\t}};\n" for t in tattr) + "\t\t\t\t};\n\t\t\t}"
add("PBXProject", uid("project"), "Project object", obj("PBXProject", attributes=attrs, buildConfigurationList=f"{pc} /* configs */", developmentRegion="en", hasScannedForEncodings=0, knownRegions=["en", "he", "Base"], mainGroup=g, minimizedProjectReferenceProxies=1, preferredProjectObjectVersion=77, productRefGroup=f"{pg} /* Products */", projectDirPath='""', projectRoot='""', targets=targets))
out = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 77;\n\tobjects = {\n"
for k in sorted(sec): out += f"\n/* Begin {k} section */\n" + "".join(sec[k]) + f"/* End {k} section */\n"
out += f"\t}};\n\trootObject = {uid('project')} /* Project object */;\n}}\n"
open(os.path.join(ROOT, "Tick.xcodeproj/project.pbxproj"), "w").write(out)
print("project written:", len(targets), "targets, version", VERSION)
