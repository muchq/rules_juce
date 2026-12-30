"""Bazel targets for JUCE 9 audio plug-ins."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc:objc_library.bzl", "objc_library")
load(":binary_data.bzl", _juce_binary_data = "juce_binary_data")
load(":plist.bzl", "info_plist")

juce_binary_data = _juce_binary_data

_MAC = "@platforms//os:macos"
_LINUX = "@platforms//os:linux"
_APPLE = select({_MAC: True, "//conditions:default": False})
_STRIP = select({
    Label("//juce:linux_debug"): [],
    _LINUX: ["-Wl,--strip-debug"],
    "//conditions:default": [],
})
_LETTERS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
_ALNUM = _LETTERS + "0123456789"
_COMPATIBLE = select({
    _MAC: [],
    _LINUX: ["@platforms//cpu:x86_64"],
    "//conditions:default": ["@platforms//:incompatible"],
})

def _code(s):
    if len(s) != 4 or not s.isalnum():
        fail("Expected a four-character alphanumeric plug-in or manufacturer code, got " + s)
    return "'%s'" % s

def _check_bundle_id(bundle_id):
    if not bundle_id or bundle_id.strip(_ALNUM + ".-"):
        fail("Invalid bundle ID")

def _version_code(version):
    parts = version.split(".")
    if len(parts) != 3 or not all([s.isdigit() and int(s) <= 255 for s in parts]):
        fail("Expected version major.minor.patch with components from 0 to 255")
    return int(parts[0]) * 65536 + int(parts[1]) * 256 + int(parts[2])

def _plist(ctx):
    a = ctx.attr
    component = ""
    if a.format == "au":
        component = """    <key>AudioComponents</key>
    <array><dict>
        <key>name</key><string>{vendor}: {name}</string>
        <key>description</key><string>{name}</string>
        <key>factoryFunction</key><string>{name}AUFactory</string>
        <key>manufacturer</key><string>{maker}</string>
        <key>type</key><string>{kind}</string>
        <key>subtype</key><string>{code}</string>
        <key>version</key><integer>{version}</integer>
    </dict></array>
""".format(
            name = a.product,
            vendor = a.manufacturer,
            maker = a.manufacturer_code,
            kind = a.au_type,
            code = a.plugin_code,
            version = _version_code(a.version),
        )
    return info_plist(
        a.product,
        a.bundle_id,
        a.version,
        app = a.format == "app",
        icon = bool(a.icon),
        info = a.info,
        more = component,
    )

def _bundle_impl(ctx):
    a = ctx.attr
    suffix = {"au": ".component", "vst3": ".vst3", "app": ".app"}[a.format]
    out = ctx.actions.declare_directory(a.product + suffix)
    executable = "MacOS/" + a.product if a.apple else "x86_64-linux/" + a.product + ".so"
    inputs = [ctx.file.binary]
    args = [out.path, executable, ctx.file.binary.path]
    if a.apple:
        plist = ctx.actions.declare_file(ctx.label.name + ".plist")
        ctx.actions.write(plist, _plist(ctx))
        inputs.append(plist)
        args.append(plist.path)
        if ctx.file.icon:
            inputs.append(ctx.file.icon)
            args.append(ctx.file.icon.path)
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
        "format": attr.string(values = ["vst3", "au", "app"]),
        "icon": attr.label(allow_single_file = [".icns"]),
        "info": attr.string_dict(),
        "manufacturer": attr.string(),
        "manufacturer_code": attr.string(),
        "plugin_code": attr.string(),
        "product": attr.string(),
        "version": attr.string(),
        "_tool": attr.label(default = Label("//juce:bundle"), executable = True, cfg = "exec"),
    },
)

def _app(name, bundle, srcs, deps, bundle_id, version, icon = None, info = {}, local_defines = [], visibility = None):
    cc_binary(
        name = name,
        srcs = srcs,
        stamp = 0,
        # ALSA is provided by the host at runtime. Its own glibc references
        # can be newer than the Zig sysroot used to link our executable.
        linkopts = _STRIP + select({_LINUX: ["-Wl,--allow-shlib-undefined"], "//conditions:default": []}),
        local_defines = local_defines,
        linkstatic = True,
        deps = deps,
        target_compatible_with = _COMPATIBLE,
        visibility = visibility,
    )
    _bundle(
        name = bundle,
        product = name,
        format = "app",
        binary = ":" + name,
        apple = True,
        bundle_id = bundle_id,
        icon = icon,
        info = info,
        version = version,
        target_compatible_with = [_MAC],
        visibility = visibility,
    )

def juce_app(name, srcs, bundle_id, version = "1.0.0", deps = [], icon = None, info = {}, visibility = None):
    """Declare an app with a main() of its own.

    Makes the executable `<name>`, and on macOS `<name>_app`, which is `<name>.app`.
    Both link //juce:app.

    Args:
      name: Of the executable, and of the app on macOS.
      srcs: C++ sources and private headers, with main() or START_JUCE_APPLICATION.
      bundle_id: Reverse-DNS bundle identifier. Not that of a plug-in it shares code with.
      version: Three numbers.
      deps: C++ libraries. Use JUCE's from here, as in //juce:processors.
      icon: An .icns file for macOS.
      info: More of Info.plist, as strings by key. An app that opens an audio input needs an
        NSMicrophoneUsageDescription.
      visibility: Visibility of the executable and the app.
    """
    if not name or name.strip(_ALNUM + "_-"):
        fail("App name may contain letters, numbers, hyphens and underscores")
    _check_bundle_id(bundle_id)
    parts = version.split(".")
    if len(parts) != 3 or not all([s.isdigit() for s in parts]):
        fail("Expected version major.minor.patch")
    _app(
        name = name,
        bundle = name + "_app",
        srcs = srcs,
        deps = deps + [Label("//juce:app")],
        bundle_id = bundle_id,
        version = version,
        icon = icon,
        info = info,
        visibility = visibility,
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
    _check_bundle_id(bundle_id)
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
        compatible = [_MAC] if fmt == "au" else _COMPATIBLE
        if fmt == "standalone":
            # JUCE supplies main(), device selection, MIDI routing and a window.
            _app(
                name = name,
                bundle = target + "_app",
                srcs = sources,
                deps = [":" + processor, Label("@juce//:standalone")],
                bundle_id = bundle_id,
                version = version,
                info = {"NSMicrophoneUsageDescription": "Use the selected audio input device."},
                local_defines = ["JucePlugin_Build_Standalone=1", "JUCE_STANDALONE_APPLICATION=1"],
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
            linkopts = _STRIP + select({
                _LINUX: ["-Wl,--version-script=$(execpath %s)" % export_map],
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
