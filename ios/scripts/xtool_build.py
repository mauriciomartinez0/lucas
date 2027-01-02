#!/usr/bin/env python3
"""Build Lucas on Linux with xtool, without Xcode.

    python3 ios/scripts/xtool_build.py                    # Lucas-<version>.ipa in the repository root
    python3 ios/scripts/xtool_build.py --expand           # only replaces the macros, in place (CI)
    python3 ios/scripts/xtool_build.py --take-assets IPA  # after changing an .xcassets, from a GitHub build

Two things Xcode does have no Linux version, so this script supplies them:

- SwiftData's macros (@Model and @Query). It writes the code they would generate in a copy of the sources; the app's
  own sources do not change. The "Open a store from the macros" job of ios.yml proves that the stored data is the same.
- Compiling the asset catalogs. ios/Prebuilt has the result of a GitHub build, with a hash of the catalogs.
"""
import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

IOS = Path(__file__).resolve().parent.parent
STAGE = IOS / "Generated" / "xtool"
PREBUILT = IOS / "Prebuilt"
SOURCES = {"Pulso": ["Pulso", "Shared"], "PulsoWidget": ["PulsoWidget", "Shared"]}
CATALOGS = [IOS / "Pulso/AppIcon.xcassets", IOS / "Shared/Theme.xcassets"]
ASSETS = ["Assets.car", "AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png", "PlugIns/PulsoWidget.appex/Assets.car"]
# The SDK that GitHub builds with. iOS changes the look of system controls for apps built with a newer one, and the
# screenshots are reviewed with this one.
SDK_VERSION = (18, 5)


def fail(message):
    sys.exit(f"xtool_build: {message}")


# MARK: Macros

MODEL = re.compile(r"^@Model\nfinal class (\w+) \{\n(.*?)^\}\n", re.M | re.S)
STORED = re.compile(r"^    (?:@Attribute\((?P<options>[.\w, ]+)\) )?(?P<access>private )?var (?P<name>\w+): (?P<type>[\w.<>\[\]]+\??)$")
QUERY = re.compile(r"^(?P<indent> +)@Query(?P<arguments>\(.*\))?\s+private var (?P<name>\w+): \[(?P<model>\w+)\]$", re.M)


def expand_model(match):
    name, body = match.groups()
    properties, lines = [], []
    for line in body.split("\n"):
        stored = STORED.match(line)
        if not stored:
            # A computed property ends in "{". Anything else at this level is a form this script does not know.
            if re.match(r"    (@|(\w+ )*(var|let) )", line) and not line.endswith("{"):
                fail(f"{name}: cannot expand «{line.strip()}»")
            lines.append(line)
            continue
        p = stored["name"]
        properties.append((p, stored["options"]))
        # In one line, so that the compiler's messages keep the line numbers.
        lines.append(
            f"    {stored['access'] or ''}var {p}: {stored['type']} {{ "
            f"@storageRestrictions(accesses: _$backingData, initializes: _{p}) init(initialValue) {{ "
            f"_$backingData.setValue(forKey: \\.{p}, to: initialValue); _{p} = _SwiftDataNoType() }} "
            f"get {{ _$observationRegistrar.access(self, keyPath: \\.{p}); return self.getValue(forKey: \\.{p}) }} "
            f"set {{ _$observationRegistrar.withMutation(of: self, keyPath: \\.{p}) {{ self.setValue(forKey: \\.{p}, to: newValue) }} }} "
            f"}}; private var _{p}: _SwiftDataNoType"
        )
    if not properties:
        fail(f"{name} has no stored properties")
    backing = f"any SwiftData.BackingData<{name}>"
    metadata = ", ".join(
        f'.init(name: "{p}", keypath: \\{name}.{p}, defaultValue: nil, '
        f"metadata: {f'SwiftData.Schema.Attribute({options})' if options else 'nil'})"
        for p, options in properties
    )
    members = "; ".join([
        f"private var _$backingData: {backing} = {name}.createBackingData()",
        f"var persistentBackingData: {backing} {{ get {{ _$backingData }} set {{ _$backingData = newValue }} }}",
        f"static var schemaMetadata: [SwiftData.Schema.PropertyMetadata] {{ [{metadata}] }}",
        f"required init(backingData: {backing}) {{ "
        + "; ".join(f"_{p} = _SwiftDataNoType()" for p, _ in properties)
        + "; self.persistentBackingData = backingData }",
        "private let _$observationRegistrar = Observation.ObservationRegistrar()",
        "struct _SwiftDataNoType {}",
    ])
    conformances = f"extension {name}: SwiftData.PersistentModel {{}}; extension {name}: Observation.Observable {{}}"
    return f"{conformances}\nfinal class {name} {{ {members}\n" + "\n".join(lines) + "}\n"


def expand_query(match):
    name, model = match["name"], match["model"]
    lines = "\n" * match[0].count("\n")
    return (
        # Not private: before Swift 6.4 that would make the view's automatic initializer private too.
        f"{match['indent']}var _{name}: SwiftData.Query<{model}, [{model}]> = Query{match['arguments'] or '()'}"
        f"; private var {name}: [{model}] {{ _{name}.wrappedValue }}{lines}"
    )


def expand(text, file):
    text = MODEL.sub(expand_model, text)
    text = QUERY.sub(expand_query, text)
    code = re.sub(r"//.*", "", text)
    if left := re.search(r"@(Model|Query|Attribute|Relationship|Transient|ModelActor)\b", code):
        fail(f"{file}: {left[0]} is in a form this script does not know")
    if "Observation.Observable {}" in text:
        text = "import Observation; " + text
    if "#Predicate" in code:
        # The filters' macro does exist on Linux, but it names a module that iOS does not have (see package()).
        text = "import FoundationEssentials; " + text
    return text


# MARK: Project

def settings():
    lines = (IOS / "Config/Shared.xcconfig").read_text().splitlines()
    return dict(re.split(r"\s*=\s*", line, maxsplit=1) for line in lines if "=" in line and not line.startswith("//"))


def info_plist(target, values):
    import yaml

    spec = yaml.safe_load((IOS / "project.yml").read_text())["targets"][target]
    text = json.dumps(spec["info"]["properties"])
    text = re.sub(r"\$\((\w+)\)", lambda m: values[m[1]], text)
    info = json.loads(text) | {
        "CFBundleIdentifier": spec["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"],
        "CFBundleName": target,
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": values["IPHONEOS_DEPLOYMENT_TARGET"],
        "NSAccentColorName": spec["settings"]["base"]["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"],
        "UIDeviceFamily": [int(values["TARGETED_DEVICE_FAMILY"])],
        "UIRequiredDeviceCapabilities": ["arm64"],
    }
    if spec["type"] == "application":
        icon = {"CFBundleIconFiles": ["AppIcon60x60"], "CFBundleIconName": "AppIcon"}
        info["CFBundleIcons"] = {"CFBundlePrimaryIcon": icon}
    return info


def localized_strings():
    """The two files Xcode makes from the string catalog: plain texts, and texts with a plural."""
    catalog = json.loads((IOS / "Pulso/Resources/Localizable.xcstrings").read_text())
    plain, plurals = {}, {}
    for key, entry in catalog["strings"].items():
        spanish = entry.get("localizations", {}).get("es")
        if not spanish:
            continue
        if "stringUnit" in spanish:
            plain[key] = spanish["stringUnit"]["value"]
        elif list(spanish["variations"]) == ["plural"] and key.count("%") == 1 and "%lld" in key:
            forms = {form: unit["stringUnit"]["value"] for form, unit in spanish["variations"]["plural"].items()}
            rule = {"NSStringFormatSpecTypeKey": "NSStringPluralRuleType", "NSStringFormatValueTypeKey": "lld"}
            plurals[key] = {"NSStringLocalizedFormatKey": "%#@value@", "value": rule | forms}
        else:
            fail(f"Localizable.xcstrings: cannot convert «{key}»")
    return {"Localizable.strings": plain, "Localizable.stringsdict": plurals}


def package(version):
    return f"""// swift-tools-version: 6.0
import PackageDescription

let settings: [SwiftSetting] = [.swiftLanguageMode(.v6)]
let package = Package(
    name: "Lucas",
    platforms: [.iOS("{version}")],
    products: [
        .library(name: "Pulso", targets: ["Pulso"]),
        .library(name: "PulsoWidget", targets: ["PulsoWidget"]),
    ],
    dependencies: [.package(path: "../../Packages/PulsoCore")],
    targets: [
        // On Linux, #Predicate writes code for this module; iOS has the same things in Foundation.
        .target(name: "FoundationEssentials"),
        .target(
            name: "Pulso",
            dependencies: ["PulsoCore", .product(name: "BitacoraLink", package: "PulsoCore"), "FoundationEssentials"],
            swiftSettings: settings
        ),
        .target(
            name: "PulsoWidget", dependencies: ["PulsoCore", "FoundationEssentials"], swiftSettings: settings,
            // iOS starts an extension in its own code and looks for "main" later: without this the linker drops it all.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]
        ),
    ]
)
"""


def write(path, content):
    """Leaves an equal file alone, so that the next build only compiles what changed."""
    data = content if isinstance(content, bytes) else content.encode()
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)
    return path


def stage(values):
    kept, resources = set(), {}
    for target, folders in SOURCES.items():
        for folder in folders:
            for file in sorted((IOS / folder).rglob("*.swift")):
                kept.add(write(STAGE / "Sources" / target / file.relative_to(IOS), expand(file.read_text(), file.name)))
        files = sorted((IOS / "Shared/Fonts").iterdir()) + [IOS / "Pulso/PrivacyInfo.xcprivacy"]
        prebuilt = PREBUILT if target == "Pulso" else PREBUILT / "PlugIns/PulsoWidget.appex"
        files += [file for file in sorted(prebuilt.iterdir()) if file.suffix in (".car", ".png")]
        resources[target] = [write(STAGE / "Resources" / target / file.name, file.read_bytes()) for file in files]
        write(STAGE / f"{target}-Info.plist", plistlib.dumps(info_plist(target, values)))
        write(STAGE / f"{target}.entitlements", (IOS / target / f"{target}.entitlements").read_bytes())
    for name, content in localized_strings().items():
        write(STAGE / "Resources/Pulso/es.lproj" / name, plistlib.dumps(content, fmt=plistlib.FMT_BINARY))
    resources["Pulso"].append(STAGE / "Resources/Pulso/es.lproj")
    kept.add(write(STAGE / "Sources/FoundationEssentials/Foundation.swift", "@_exported import Foundation\n"))
    for file in (STAGE / "Sources").rglob("*.swift"):
        if file not in kept:
            file.unlink()
    write(STAGE / "Package.swift", package(values["IPHONEOS_DEPLOYMENT_TARGET"]))

    def product(target):
        return {
            "product": target,
            "bundleID": plistlib.loads((STAGE / f"{target}-Info.plist").read_bytes())["CFBundleIdentifier"],
            "infoPath": f"{target}-Info.plist",
            "entitlementsPath": f"{target}.entitlements",
            "resources": [str(file.relative_to(STAGE)) for file in resources[target]],
        }

    # JSON is valid YAML.
    config = {"version": 1, "skipLSP": True} | product("Pulso") | {"extensions": [product("PulsoWidget")]}
    write(STAGE / "xtool.yml", json.dumps(config, indent=2))


# MARK: Assets

def catalogs_hash():
    digest = hashlib.sha256()
    for catalog in CATALOGS:
        for file in sorted(path for path in catalog.rglob("*") if path.is_file()):
            digest.update(str(file.relative_to(IOS)).encode() + b"\0" + file.read_bytes())
    return digest.hexdigest()


def take_assets(ipa):
    with zipfile.ZipFile(ipa) as archive:
        for name in ASSETS:
            write(PREBUILT / name, archive.read(f"Payload/Pulso.app/{name}"))
    write(PREBUILT / "catalogs.sha256", catalogs_hash() + "\n")


# MARK: Binary

def set_sdk_version(binary):
    """Writes SDK_VERSION in the load command where the linker noted the SDK."""
    data = bytearray(binary.read_bytes())
    magic, _, _, _, count = struct.unpack_from("<5I", data)
    if magic != 0xFEEDFACF:
        fail(f"{binary.name} is not an arm64 executable")
    offset = 32
    for _ in range(count):
        command, size = struct.unpack_from("<2I", data, offset)
        if command == 0x32:  # LC_BUILD_VERSION
            struct.pack_into("<I", data, offset + 16, SDK_VERSION[0] << 16 | SDK_VERSION[1] << 8)
            binary.write_bytes(data)
            return
        offset += size
    fail(f"{binary.name} has no LC_BUILD_VERSION")


def build(output):
    xtool = os.environ.get("XTOOL") or shutil.which("xtool") or fail("xtool is not installed")
    if (PREBUILT / "catalogs.sha256").read_text().strip() != catalogs_hash():
        fail("an .xcassets changed since ios/Prebuilt was made: build it in GitHub and use --take-assets")
    values = settings()
    stage(values)
    subprocess.run([xtool, "dev", "build", "--configuration", "release"], cwd=STAGE, check=True)

    app = STAGE / "xtool/Pulso.app"
    for binary in (app / "Pulso", app / "PlugIns/PulsoWidget.appex/PulsoWidget"):
        if b"/SwiftData.framework/" not in binary.read_bytes():
            fail(f"{binary.name} was linked without its code")
        # xtool install signs again, with the entitlements that are already in each executable.
        if b"group.com.mauromm.pulso" not in binary.read_bytes():
            fail(f"{binary.name} has no App Group: the widget would not see the data")
        set_sdk_version(binary)

    output = output or IOS.parent / f"{values['APP_NAME']}-{values['MARKETING_VERSION']}.ipa"
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
        for file in sorted(path for path in app.rglob("*") if path.is_file()):
            archive.write(file, Path("Payload") / file.relative_to(app.parent))
    print(f"{output}  ({output.stat().st_size / 1e6:.1f} MB)")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--output", type=Path, help="where to write the installer")
    parser.add_argument("--expand", action="store_true", help="replace the macros in the sources themselves and stop")
    parser.add_argument("--stage", action="store_true", help="prepare the xtool project and stop")
    parser.add_argument("--take-assets", type=Path, metavar="IPA", help="refresh ios/Prebuilt from a GitHub build")
    options = parser.parse_args()
    if options.expand:
        for folder in ("Pulso", "PulsoWidget", "Shared"):
            for file in (IOS / folder).rglob("*.swift"):
                write(file, expand(file.read_text(), file.name).replace("import FoundationEssentials; ", ""))
    elif options.take_assets:
        take_assets(options.take_assets)
    elif options.stage:
        stage(settings())
    else:
        build(options.output)


if __name__ == "__main__":
    main()
