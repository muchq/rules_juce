"""What becomes a notice, from a small bill of materials."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//juce:notices.bzl", "collect", "comment_naming")

def _package(name, license = "MIT", version = "1.0"):
    return {
        "SPDXID": name,
        "licenseDeclared": license,
        "name": name,
        "sourceInfo": "Vendored at modules/%s in the JUCE source tree; changed" % name,
        "versionInfo": version,
    }

def _contains(module, package):
    return {"relatedSpdxElement": package, "relationshipType": "CONTAINS", "spdxElementId": module}

_BILL = {
    "packages": [
        _package("ours"),
        _package("not_ours"),
        _package("png", version = "NOASSERTION"),
        _package("jpeg"),
        _package("free", license = "LicenseRef-Public-Domain"),
        _package("silent"),
    ],
    "relationships": [
        _contains("ours", "png"),
        _contains("ours", "free"),
        _contains("not_ours", "jpeg"),
        {"relatedSpdxElement": "jpeg", "relationshipType": "DEPENDS_ON", "spdxElementId": "ours"},
    ],
}
_TEXTS = {"modules/png": ["PNG terms", "Terms of what is in it"]}

def _find(folder):
    return _TEXTS.get(folder, [])

def _collect_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, struct(
        missing = [],
        notices = [
            {"license": "MIT", "name": "png", "text": "PNG terms\n\nTerms of what is in it", "version": ""},
            {"license": "Public domain", "name": "free", "text": "In the public domain.", "version": "1.0"},
        ],
    ), collect(_BILL, ["ours"], [], _find))

    # Something without terms is reported, unless it is left out by name.
    silent = dict(_BILL, relationships = [_contains("ours", "silent")])
    asserts.equals(env, ["silent"], collect(silent, ["ours"], [], _find).missing)
    asserts.equals(env, struct(missing = [], notices = []), collect(silent, ["ours"], ["silent"], _find))

    # So is a module that the bill doesn't know, which would hide all it contains.
    asserts.equals(env, ["renamed"], collect(_BILL, ["renamed"], [], _find).missing)
    return unittest.end(env)

collect_test = unittest.make(_collect_impl)

def _comment_naming_impl(ctx):
    env = unittest.begin(ctx)
    source = "/* Ours */\nint a;\n/*\n * By Ann\n *\n *   Keep this.\n */\nint b;  // Bob"
    asserts.equals(env, "By Ann\n\nKeep this.", comment_naming("Ann", source))
    asserts.equals(env, None, comment_naming("Bob", source))
    return unittest.end(env)

comment_naming_test = unittest.make(_comment_naming_impl)
