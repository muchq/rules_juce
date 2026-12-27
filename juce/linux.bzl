"""Debian x86-64 development files layered over the compiler's libc sysroot."""

_PACKAGES = [
    # Predates ALSA's MIDI 2.0 API. JUCE weak-links that API, but linking a library
    # that has it adds a symbol version requirement that Ubuntu 24.04 can't load.
    ("pool/main/a/alsa-lib/libasound2-dev_1.2.8-1+b1_amd64.deb", "6eddd5b43c03cdd769f6b6f4506abcbc84c19d4bada2b3036d1fd921a9875d7a"),
    ("pool/main/a/alsa-lib/libasound2_1.2.8-1+b1_amd64.deb", "44c77b076a7b11ae99712439022d822245b1994c435da564ebd320bb676faf4c"),
    ("pool/main/libx/libx11/libx11-dev_1.8.12-1_amd64.deb", "530de60c9c6dadd997ae7d74eca2a41b25e849373a5ad5dcdb619aa05713d6e0"),
    ("pool/main/libx/libxext/libxext-dev_1.3.4-1+b3_amd64.deb", "e6bd898976d762a6955ec465870e7f12a3b149f4c5b231b0687e293ed5726532"),
    ("pool/main/libx/libxcomposite/libxcomposite-dev_0.4.6-1_amd64.deb", "2bc810b18f2465d515032db70fbac77c2bb604ced67962960e7ff2f935cc9112"),
    ("pool/main/libx/libxcursor/libxcursor-dev_1.2.3-1_amd64.deb", "57f2fc575496edc9f3dd286423494499d231a8b1cdb417bb8401f6b66b584a26"),
    ("pool/main/libx/libxfixes/libxfixes-dev_6.0.0-2+b4_amd64.deb", "1070e0721765992c5355a9585f6eae9e0d11437a7d2b4a2c28123e6e5b0c0b2f"),
    ("pool/main/libx/libxinerama/libxinerama-dev_1.1.4-3+b4_amd64.deb", "711206b2a759461fe27b86099c4b593cb80c1f558fa64dd92239706f8c2a43b3"),
    ("pool/main/libx/libxrandr/libxrandr-dev_1.5.4-1+b3_amd64.deb", "e408e4f8c77135725e9055d445635587225839a929d348c04b85adfa84bdefb1"),
    ("pool/main/libx/libxrender/libxrender-dev_0.9.12-1_amd64.deb", "55121741c44e03cbeb03dabb5721ded1341c987f055d7cae991de7431c9edfa6"),
    ("pool/main/libx/libxi/libxi-dev_1.8.2-1_amd64.deb", "be3ca6202327858845aa0a8d70374b08dae5c89250ad8997256e02b2833501d3"),
    ("pool/main/libx/libxau/libxau-dev_1.0.11-1_amd64.deb", "1e29410af794a3d3790aab9fa0c1b0ec9324697502e982fce4dcdd4610ce3e8a"),
    ("pool/main/libx/libxdmcp/libxdmcp-dev_1.1.5-1_amd64.deb", "bc845297d20cf63388c6b248d9ee169a3890347cb1c29bcd9f771684bf17b528"),
    ("pool/main/libx/libxcb/libxcb1-dev_1.17.0-2+b1_amd64.deb", "669949f8d5dff76616630d839b9047b76af553c62c376458094bd759f8fdb903"),
    ("pool/main/x/xorgproto/x11proto-dev_2024.1-1_all.deb", "6a6764500eb8171d3cd6d793c09902974f8ea87bd20c68d9eac5f1eeaf3fc407"),
    ("pool/main/f/freetype/libfreetype-dev_2.13.3+dfsg-1+deb13u2_amd64.deb", "7cf36283c8920451fe39435e24675bf4a354340c3fd107155af2bdf449f820df"),
    ("pool/main/f/fontconfig/libfontconfig-dev_2.15.0-2.3_amd64.deb", "e7c533d87da316da3b127d136c0d1f0238a936c4b0797cb5ab67ebac3cf7151e"),
    ("pool/main/f/freetype/libfreetype6_2.13.3+dfsg-1+deb13u2_amd64.deb", "b57a449c874f2cc126a48149daa27b8d1a8935fbf1609ccfe28ca1610d00ee29"),
    ("pool/main/f/fontconfig/libfontconfig1_2.15.0-2.3_amd64.deb", "7ae91ec59857cc8e375eb2bdd371a4a69daea38f7787d06d474a847867d852b1"),
]

# The live pool drops a version once it is superseded. The snapshot keeps it.
# A new pin needs a snapshot from after its version was published.
_MIRRORS = [
    "https://deb.debian.org/debian/",
    "https://snapshot.debian.org/archive/debian/20261220T000000Z/",
]

def _linux_deps(ctx):
    for path, checksum in _PACKAGES:
        ctx.download_and_extract(
            url = [mirror + path.replace("+", "%2B") for mirror in _MIRRORS],
            sha256 = checksum,
            type = "deb",
        )
        ctx.extract("data.tar.xz")
    ctx.file("BUILD.bazel", """
load("@rules_cc//cc:cc_library.bzl", "cc_library")

# Use declared file paths instead of Bazel's -l:SONAME form, which Zig's
# driver cannot resolve. The resulting DT_NEEDED entries use the SONAMEs.
LIBRARIES = glob([
    "usr/lib/x86_64-linux-gnu/libfontconfig.so.1.*",
    "usr/lib/x86_64-linux-gnu/libfreetype.so.6.*",
])

cc_library(
    name = "linux_deps",
    hdrs = glob(["usr/include/**/*.h"], exclude = ["usr/include/alsa/**", "usr/include/sys/asoundlib.h", "usr/include/asoundlib.h"]),
    includes = ["usr/include", "usr/include/freetype2"],
    additional_linker_inputs = LIBRARIES,
    linkopts = ["$(execpath :%s)" % lib for lib in LIBRARIES],
    visibility = ["//visibility:public"],
)

ALSA = glob(["usr/lib/x86_64-linux-gnu/libasound.so.2.*"])

cc_library(
    name = "alsa",
    hdrs = glob(["usr/include/alsa/**/*.h"]),
    includes = ["usr/include"],
    additional_linker_inputs = ALSA,
    linkopts = ["$(execpath :%s)" % lib for lib in ALSA],
    visibility = ["//visibility:public"],
)
""")

linux_deps = repository_rule(implementation = _linux_deps)
