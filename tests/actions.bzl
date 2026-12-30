"""Check the custom actions on actual plug-in and asset targets."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

def _check_spawn(env, action, inputs):
    # The tool may bring its own runfiles. Every path passed to it must
    # still be a declared input or the single declared output.
    paths = [f.path for f in action.inputs.to_list()]
    for path in [action.argv[0]] + inputs:
        asserts.true(env, path in paths, "Undeclared action input: " + path)
    asserts.equals(env, [action.argv[1]], [f.path for f in action.outputs.to_list()])
    asserts.equals(env, {}, action.env)

def _bundle_impl(ctx):
    env = analysistest.begin(ctx)
    actions = analysistest.target_actions(env)
    bundles = [a for a in actions if a.mnemonic == "JuceBundle"]
    asserts.equals(env, 1, len(bundles))
    for action in bundles:
        _check_spawn(env, action, action.argv[3:])
        asserts.true(env, action.outputs.to_list()[0].is_directory)
        apple = ctx.target_platform_has_constraint(ctx.attr._mac[platform_common.ConstraintValueInfo])
        asserts.equals(env, (6 if ctx.attr.icon else 5) if apple else 4, len(action.argv))
        if apple:
            metadata = [f.path for a in actions if a.mnemonic == "FileWrite" for f in a.outputs.to_list()]
            asserts.equals(env, metadata, action.argv[4:5])

    return analysistest.end(env)

bundle_action_test = analysistest.make(
    _bundle_impl,
    attrs = {
        "icon": attr.bool(),
        "_mac": attr.label(default = "@platforms//os:macos"),
    },
)

def _assets_impl(ctx):
    env = analysistest.begin(ctx)
    actions = analysistest.target_actions(env)
    generators = [a for a in actions if a.mnemonic == "JuceBinaryData"]
    asserts.equals(env, 1, len(generators))
    for action in generators:
        assets = action.argv[5::2]
        _check_spawn(env, action, assets)
        asserts.equals(env, ["all-bytes.bin", "empty.dat"], [p.split("/")[-1] for p in assets])
        headers = [f.basename for a in actions if a.mnemonic == "FileWrite" for f in a.outputs.to_list()]
        asserts.equals(env, [action.argv[2]], headers)

    return analysistest.end(env)

asset_action_test = analysistest.make(_assets_impl)

def _links_impl(ctx):
    env = analysistest.begin(ctx)
    links = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    asserts.equals(env, 1, len(links))
    asserts.equals(env, ctx.attr.stripped, "-Wl,--strip-debug" in links[0].argv)
    return analysistest.end(env)

_debug_link_test = analysistest.make(
    _links_impl,
    attrs = {"stripped": attr.bool()},
    config_settings = {"//command_line_option:compilation_mode": "dbg"},
)

_release_link_test = analysistest.make(
    _links_impl,
    attrs = {"stripped": attr.bool()},
    config_settings = {"//command_line_option:compilation_mode": "opt"},
)

def strip_tests(name, target_under_test):
    """A debug build on Linux keeps what a debugger needs, and a release leaves it out."""
    _debug_link_test(
        name = name + "_debug_test",
        target_compatible_with = ["@platforms//os:linux"],
        target_under_test = target_under_test,
    )
    _release_link_test(
        name = name + "_release_test",
        stripped = True,
        target_compatible_with = ["@platforms//os:linux"],
        target_under_test = target_under_test,
    )
