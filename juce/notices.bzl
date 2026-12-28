"""Collects the notices for JUCE and the libraries inside it.

JUCE lists what each of its modules contains in JUCE.spdx.json, and ships the
terms of each beside its source.
"""

load(":modules.bzl", "PLUGIN_MODULES")

# In those modules, but not in a plug-in.
_LEFT_OUT = [
    "@juce-framework/webview",
    "AAX SDK",
    # Only for hosting LV2.
    "LV2",
    "lilv",
    "serd",
    "sord",
    "sratom",
]

# Sources with terms of their own, by whose they are.
_IN_SOURCES = {
    "hb-algs.hh": "Zilong Tan",
    "hb-ucd.cc": "Grigori Goronzy",
}

_PUBLIC_DOMAIN = "LicenseRef-Public-Domain"

def collect(bill, modules, left_out, find):
    """Makes a notice for each library in some modules.

    Args:
      bill: An SPDX document, decoded.
      modules: The JUCE modules that are compiled in.
      left_out: Names of libraries that aren't, though those modules contain them.
      find: Given a library's folder, returns the texts of its license files.

    Returns:
      A struct of the notices, and the names missing from the bill or without terms.
    """
    packages = {p["SPDXID"]: p for p in bill["packages"]}
    ids = {p["name"]: p["SPDXID"] for p in bill["packages"]}
    missing = [m for m in modules if m not in ids]
    owners = [ids[m] for m in modules if m in ids]
    notices = []
    for relationship in bill["relationships"]:
        if relationship["relationshipType"] != "CONTAINS" or relationship["spdxElementId"] not in owners:
            continue
        package = packages[relationship["relatedSpdxElement"]]
        name = package["name"]
        if name in left_out:
            continue
        license = package["licenseDeclared"]
        if license == _PUBLIC_DOMAIN:
            license = "Public domain"
            texts = ["In the public domain."]
        else:
            texts = find(package["sourceInfo"].removeprefix("Vendored at ").partition(" in the JUCE source tree")[0])
        if not texts:
            missing.append(name)
            continue
        version = package["versionInfo"]
        notices.append({
            "license": license,
            "name": name,
            "text": "\n\n".join(texts),
            "version": "" if version == "NOASSERTION" else version,
        })
    return struct(missing = missing, notices = notices)

def comment_naming(holder, source):
    """The C comment in a source file that names a copyright holder, or None."""
    for part in source.split("/*")[1:]:
        comment = part.partition("*/")[0]
        if holder in comment:
            lines = [line.strip().removeprefix("*").strip() for line in comment.split("\n")]
            return "\n".join(lines).strip()
    return None

def _license_files(folder):
    """Every file with terms at or below a folder, since a library can hold another."""
    found = []
    folders = [folder]
    for _ in range(1000):
        if not folders:
            return found
        for path in sorted(folders.pop().readdir(), key = str):
            if path.is_dir:
                folders.append(path)
            elif path.basename.startswith("LICENSE") or path.basename.startswith("COPYING") or path.basename == "FTL.TXT" or path.basename in _IN_SOURCES:
                found.append(path)
    fail("Too many folders in " + str(folder))

def _juce_notices_impl(ctx):
    bill_file = ctx.path(ctx.attr._bill)
    root = bill_file.dirname
    bill = json.decode(ctx.read(bill_file))

    def find(folder):
        folder = root.get_child(folder)
        files = _license_files(folder)
        readme = folder.get_child("README")
        if not files and readme.exists:  # Where the JPEG library has its terms.
            files = [readme]
        texts = []
        for file in files:
            text = ctx.read(file).strip()
            if file.basename in _IN_SOURCES:
                text = comment_naming(_IN_SOURCES[file.basename], text)
                if not text:
                    fail("%s doesn't name %s" % (file, _IN_SOURCES[file.basename]))
            if text not in texts:
                texts.append(text)
        return texts

    result = collect(bill, PLUGIN_MODULES, _LEFT_OUT, find)
    if result.missing:
        fail("JUCE has no terms for " + ", ".join(result.missing))
    juce = [p for p in bill["packages"] if p["name"] == "JUCE"][0]
    notices = [{
        "license": juce["licenseDeclared"],
        "name": juce["name"],
        "text": "\n\n".join([ctx.read(ctx.path(f)).strip() for f in ctx.attr._juce_terms]),
        "version": juce["versionInfo"],
    }] + result.notices
    ctx.file("notices.json", json.encode_indent(notices) + "\n")
    ctx.file("BUILD.bazel", 'exports_files(["notices.json"])\n')

juce_notices = repository_rule(
    implementation = _juce_notices_impl,
    attrs = {
        "_bill": attr.label(default = "@juce//:JUCE.spdx.json"),
        "_juce_terms": attr.label_list(default = [
            "@juce//:LICENSE.md",
            # The only copy of the AGPL in the archive.
            "@juce//:modules/juce_gui_extra/native/typescript/webview-interop/LICENSE-AGPL.md",
        ]),
    },
)
