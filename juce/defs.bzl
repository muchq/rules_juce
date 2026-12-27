"""Bazel targets for JUCE 9 audio plug-ins."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:objc_library.bzl", "objc_library")
load(":binary_data.bzl", _juce_binary_data = "juce_binary_data")

juce_binary_data = _juce_binary_data

_MAC = "@platforms//os:macos"
_LINUX = "@platforms//os:linux"
_APPLE = select({_MAC: True, "//conditions:default": False})
_LETTERS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
_ALNUM = _LETTERS + "0123456789"

def _code(s):
    if len(s) != 4 or not s.isalnum():
        fail("Expected a four-character alphanumeric plug-in or manufacturer code, got " + s)
    return "'%s'" % s

def _version_code(version):
    parts = version.split(".")
    if len(parts) != 3 or not all([s.isdigit() and int(s) <= 255 for s in parts]):
        fail("Expected version major.minor.patch with components from 0 to 255")
    return int(parts[0]) * 65536 + int(parts[1]) * 256 + int(parts[2])

def _plist(ctx):
    a = ctx.attr
    component = ""
    if a.format == "standalone":
        component = """
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Use the selected audio input device.</string>"""
    if a.format == "au":
        component = """
    <key>AudioComponents</key>
    <array><dict>
        <key>name</key><string>{vendor}: {name}</string>
        <key>description</key><string>{name}</string>
        <key>factoryFunction</key><string>{name}AUFactory</string>
        <key>manufacturer</key><string>{maker}</string>
        <key>type</key><string>{kind}</string>
        <key>subtype</key><string>{code}</string>
        <key>version</key><integer>{version}</integer>
    </dict></array>""".format(
            name = a.product,
            vendor = a.manufacturer,
            maker = a.manufacturer_code,
            kind = a.au_type,
            code = a.plugin_code,
            version = _version_code(a.version),
        )
    return """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>{name}</string>
    <key>CFBundleIdentifier</key><string>{identifier}</string>
    <key>CFBundleName</key><string>{name}</string>
    <key>CFBundlePackageType</key><string>{package_type}</string>
    <key>CFBundleShortVersionString</key><string>{version}</string>
    <key>CFBundleVersion</key><string>{version}</string>{component}
</dict>
</plist>
""".format(
        name = a.product,
        identifier = a.bundle_id,
        version = a.version,
        component = component,
        package_type = "APPL" if a.format == "standalone" else "BNDL",
    )

def _bundle_impl(ctx):
    a = ctx.attr
    suffix = {"au": ".component", "vst3": ".vst3", "standalone": ".app"}[a.format]
    out = ctx.actions.declare_directory(a.product + suffix)
    executable = "MacOS/" + a.product if a.apple else "x86_64-linux/" + a.product + ".so"
    inputs = [ctx.file.binary]
    args = [out.path, executable, ctx.file.binary.path]
    if a.apple:
        plist = ctx.actions.declare_file(ctx.label.name + ".plist")
        ctx.actions.write(plist, _plist(ctx))
        inputs.append(plist)
        args.append(plist.path)
    ctx.actions.run(
        executable = ctx.executable._tool,
        arguments = args,
        inputs = inputs,
        outputs = [out],
        mnemonic = "JuceBundle",
    )
    return [DefaultInfo(files = depset([out]))]

_bundle = rule(
    implementation = _bundle_impl,
    attrs = {
        "apple": attr.bool(),
        "au_type": attr.string(),
        "binary": attr.label(allow_single_file = True),
        "bundle_id": attr.string(),
        "format": attr.string(values = ["vst3", "au", "standalone"]),
        "manufacturer": attr.string(),
        "manufacturer_code": attr.string(),
        "plugin_code": attr.string(),
        "product": attr.string(),
        "version": attr.string(),
        "_tool": attr.label(default = Label("//juce:bundle"), executable = True, cfg = "exec"),
    },
)

def juce_plugin(
        name,
        srcs,
        manufacturer,
        manufacturer_code,
        plugin_code,
        bundle_id,
        version = "1.0.0",
        formats = ["vst3", "au"],
        deps = [],
        is_synth = False,
        midi_input = False,
        midi_output = False,
        visibility = None,
        hdrs = []):
    """Declare a shared processor and one target for each requested format.

    Use an identifier for name so the AU entry point is a valid C symbol.
    The processor must implement createPluginFilter(). Each wrapper links it
    independently and receives only the build flag for its own format.

    Args:
      name: Product name and prefix of generated targets.
      srcs: Processor sources and private headers.
      manufacturer: Vendor display name.
      manufacturer_code: Four-character vendor identifier.
      plugin_code: Four-character plug-in identifier.
      bundle_id: Reverse-DNS bundle identifier.
      version: Three decimal components in the range 0 to 255.
      formats: List of "vst3", "au" and/or "standalone". The default is VST3 and AU.
      deps: Extra C++ libraries required by the processor.
      is_synth: Advertise this plug-in as an instrument.
      midi_input: Accept MIDI events from the host.
      midi_output: Send MIDI events to the host.
      visibility: Visibility of the finished bundles.
      hdrs: Public headers exported by the processor library to its dependents.
    """
    if not name or name[0] not in _LETTERS or name.strip(_ALNUM + "_"):
        fail("Plug-in name must be an identifier starting with a letter")
    if not manufacturer or manufacturer.strip(_ALNUM + " ._-"):
        fail("Manufacturer may contain letters, numbers, spaces, dots, hyphens and underscores")
    if not bundle_id or bundle_id.strip(_ALNUM + ".-"):
        fail("Invalid bundle ID")
    if not formats or len(depset(formats).to_list()) != len(formats):
        fail("Supply one or more distinct formats")
    au_type = "aumu" if is_synth else ("aumf" if midi_input else "aufx")
    category = "Instrument|Synth" if is_synth else "Fx"
    settings = {
        "Name": json.encode(name),
        "Desc": json.encode(name),
        "Manufacturer": json.encode(manufacturer),
        "ManufacturerWebsite": '""',
        "ManufacturerEmail": '""',
        "ManufacturerCode": _code(manufacturer_code),
        "PluginCode": _code(plugin_code),
        "VersionString": json.encode(version),
        "VersionCode": _version_code(version),
        "IsSynth": int(is_synth),
        "WantsMidiInput": int(midi_input),
        "ProducesMidiOutput": int(midi_output),
        "IsMidiEffect": 0,
        "EditorRequiresKeyboardFocus": 0,
        "VSTUniqueID": "JucePlugin_PluginCode",
        "Vst3Category": json.encode(category),
        "VSTNumMidiInputs": 16,
        "VSTNumMidiOutputs": 16,
        "AUExportPrefix": name + "AU",
        "AUMainType": _code(au_type),
        "AUSubType": "JucePlugin_PluginCode",
        "AUManufacturerCode": "JucePlugin_ManufacturerCode",
        "CFBundleIdentifier": json.encode(bundle_id),
    }

    # Bazel tokenizes defines. Preserve quotes in C++ string and FourCC literals.
    defines = ["JucePlugin_%s=%s" % (key, str(value).replace("'", "\\'").replace('"', '\\"').replace(" ", "\\ ")) for key, value in settings.items()]
    processor = name + "_processor"
    cc_library(
        name = processor,
        linkstatic = True,
        srcs = srcs,
        hdrs = hdrs,
        defines = defines,
        copts = ["-fvisibility=hidden"],
        deps = [Label("@juce//:processors")] + deps,
    )
    export_map = Label("//juce:vst3.lds")
    for fmt in formats:
        if fmt not in ("vst3", "au", "standalone"):
            fail("Unknown plug-in format " + fmt)
        target = name + "_" + fmt
        sources = [Label("@juce//:" + fmt + "_sources")]
        compatible = [_MAC] if fmt == "au" else select({
            _MAC: [],
            _LINUX: ["@platforms//cpu:x86_64"],
            "//conditions:default": ["@platforms//:incompatible"],
        })
        if fmt == "standalone":
            # JUCE supplies main(), device selection, MIDI routing and a window.
            cc_binary(
                name = name,
                srcs = sources,
                stamp = 0,
                # ALSA is provided by the host at runtime. Its own glibc references
                # can be newer than the Zig sysroot used to link our executable.
                linkopts = select({_LINUX: ["-Wl,--strip-debug", "-Wl,--allow-shlib-undefined"], "//conditions:default": []}),
                local_defines = ["JucePlugin_Build_Standalone=1", "JUCE_STANDALONE_APPLICATION=1"],
                linkstatic = True,
                deps = [":" + processor, Label("@juce//:standalone")],
                target_compatible_with = compatible,
            )
            _bundle(
                name = target + "_app",
                product = name,
                format = fmt,
                binary = ":" + name,
                apple = True,
                bundle_id = bundle_id,
                version = version,
                target_compatible_with = [_MAC],
            )
            native.alias(
                name = target,
                actual = select({_MAC: ":" + target + "_app", "//conditions:default": ":" + name}),
                visibility = visibility,
            )
            continue
        flag = "JucePlugin_Build_" + fmt.upper() + "=1"
        objc_library(
            name = target + "_apple",
            non_arc_srcs = sources,
            copts = ["-std=c++17", "-fvisibility=hidden", "-D" + flag],
            deps = [":" + processor],
            alwayslink = True,
            target_compatible_with = [_MAC],
        )
        cc_binary(
            name = target + ".so",
            srcs = select({_MAC: [], "//conditions:default": sources + [Label("//juce:linux_finalize.cpp")]}),
            additional_linker_inputs = select({_LINUX: [export_map], "//conditions:default": []}),
            linkopts = select({
                _LINUX: ["-Wl,--version-script=$(execpath %s)" % export_map, "-Wl,--strip-debug"],
                "//conditions:default": [],
            }) + select({
                Label("//juce:linux_strict_link"): ["-Wl,-z,defs"],
                "//conditions:default": [],
            }),
            copts = ["-fvisibility=hidden", "-D" + flag],
            linkshared = True,
            stamp = 0,
            linkstatic = True,
            deps = select({
                _MAC: [":" + target + "_apple"],
                "//conditions:default": [":" + processor],
            }),
            target_compatible_with = compatible,
        )
        _bundle(
            name = target,
            product = name,
            format = fmt,
            binary = ":" + target + ".so",
            apple = _APPLE,
            manufacturer = manufacturer,
            manufacturer_code = manufacturer_code,
            plugin_code = plugin_code,
            au_type = au_type,
            version = version,
            bundle_id = bundle_id,
            target_compatible_with = compatible,
            visibility = visibility,
        )
