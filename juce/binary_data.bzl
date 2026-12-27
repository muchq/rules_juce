"""Generate a C++ library of embedded resources using a host tool."""

load("@rules_cc//cc:cc_library.bzl", "cc_library")

def _symbol(filename):
    parts = []
    word = ""
    for char in filename.elems():
        if char.isalnum():
            word += char
        elif word:
            parts.append(word)
            word = ""
    if word:
        parts.append(word)
    if not parts:
        fail("Asset needs an alphanumeric filename: " + filename)
    return "data_" + "_".join(parts)

def _basename(asset):
    return asset.basename

def _generate_impl(ctx):
    if not ctx.files.srcs:
        fail("juce_binary_data requires at least one asset")
    header = ctx.outputs.header
    source = ctx.outputs.source
    namespace = ctx.attr.namespace
    declarations = ["#pragma once", "#include <cstddef>", "namespace " + namespace + " {"]
    args = ctx.actions.args()
    args.add_all([source, header.basename, namespace])
    symbols = {}
    for asset in sorted(ctx.files.srcs, key = _basename):
        symbol = _symbol(asset.basename)
        for identifier in [symbol, symbol + "Size"]:
            if identifier in symbols:
                fail("Asset symbol %s collides for %s and %s" % (identifier, symbols[identifier], asset.short_path))
            symbols[identifier] = asset.short_path
        declarations.append("extern const unsigned char* const %s;" % symbol)
        declarations.append("extern const std::size_t %sSize;" % symbol)
        args.add_all([symbol, asset])
    declarations.append("}\n")
    ctx.actions.write(header, "\n".join(declarations))
    ctx.actions.run(
        executable = ctx.executable._generator,
        arguments = [args],
        inputs = ctx.files.srcs,
        outputs = [source],
        mnemonic = "JuceBinaryData",
    )

_generate = rule(
    implementation = _generate_impl,
    attrs = {
        "header": attr.output(mandatory = True),
        "namespace": attr.string(mandatory = True),
        "source": attr.output(mandatory = True),
        "srcs": attr.label_list(allow_files = True, mandatory = True),
        "_generator": attr.label(
            default = Label("//juce:embed"),
            executable = True,
            cfg = "exec",
        ),
    },
)

def juce_binary_data(name, srcs, visibility = None):
    """Expose assets as a C++ library with a generated <name>.h header.

    Args:
      name: Target name and C++ namespace, e.g. DelayArt.
      srcs: Files to embed. Each basename becomes data_<stem>_<extension>
        and a matching Size constant. Non-alphanumeric runs become underscores.
      visibility: Visibility of the generated library.
    """
    if not name or not name[0].isalpha() or not name.replace("_", "").isalnum() or "__" in name:
        fail("Use a C++ identifier starting with a letter for juce_binary_data: " + name)
    _generate(
        name = name + "_generate",
        srcs = srcs,
        header = name + ".h",
        source = name + ".cpp",
        namespace = name,
        visibility = ["//visibility:private"],
    )
    cc_library(
        name = name,
        hdrs = [name + ".h"],
        srcs = [name + ".cpp"],
        linkstatic = True,
        visibility = visibility,
    )
