"""What an Info.plist says."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("//juce:plist.bzl", "info_plist")

def _pairs(plist):
    """The keys with string values, in the order written."""
    lines = [line.strip() for line in plist.split("\n")]
    return [
        line.removeprefix("<key>").removesuffix("</string>").split("</key><string>")
        for line in lines
        if line.startswith("<key>") and line.endswith("</string>")
    ]

def _app_impl(ctx):
    env = unittest.begin(ctx)
    plist = info_plist("Pad", "com.muchq.pad", "1.2.3", app = True, icon = True, info = {
        "LSMinimumSystemVersion": "26.0",
        "NSMicrophoneUsageDescription": "Record <you> & \"friends\".",
    })
    asserts.equals(env, [
        ["CFBundleExecutable", "Pad"],
        ["CFBundleIdentifier", "com.muchq.pad"],
        ["CFBundleName", "Pad"],
        ["CFBundlePackageType", "APPL"],
        ["CFBundleShortVersionString", "1.2.3"],
        ["CFBundleVersion", "1.2.3"],
        ["CFBundleIconFile", "icon"],
        ["LSMinimumSystemVersion", "26.0"],
        ["NSMicrophoneUsageDescription", "Record &lt;you&gt; &amp; \"friends\"."],
    ], _pairs(plist))
    asserts.true(env, "<key>NSHighResolutionCapable</key><true/>" in plist)
    return unittest.end(env)

app_test = unittest.make(_app_impl)

def _plain_impl(ctx):
    env = unittest.begin(ctx)

    # An app has no icon and no reason to use the microphone unless it is given one.
    app = info_plist("Pad", "com.muchq.pad", "1.2.3", app = True)
    asserts.false(env, "Icon" in app)
    asserts.false(env, "Microphone" in app)

    plugin = info_plist("Pad", "com.muchq.pad", "1.2.3")
    asserts.true(env, ["CFBundlePackageType", "BNDL"] in _pairs(plugin))
    asserts.false(env, "NSHighResolutionCapable" in plugin)
    return unittest.end(env)

plain_test = unittest.make(_plain_impl)

def _repeats_impl(ctx):
    info_plist("Pad", "com.muchq.pad", "1.2.3", app = True, info = {ctx.attr.key: "9"})

repeats = rule(implementation = _repeats_impl, attrs = {"key": attr.string()})

def _refused_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "is set by juce_app")
    return analysistest.end(env)

refused_test = analysistest.make(_refused_impl, expect_failure = True)
