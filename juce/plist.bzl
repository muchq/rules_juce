"""The Info.plist of a macOS bundle."""

def _escape(text):
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def info_plist(name, identifier, version, app = False, icon = False, info = {}, more = ""):
    """Returns the text of an Info.plist.

    Args:
      name: Of the bundle and the executable in it.
      identifier: Reverse-DNS bundle identifier.
      version: Three decimal components.
      app: Whether it is an app, not a plug-in.
      icon: Whether Resources has an icon.icns.
      info: More keys, with string values.
      more: More entries, as XML.
    """
    strings = {
        "CFBundleExecutable": name,
        "CFBundleIdentifier": identifier,
        "CFBundleName": name,
        "CFBundlePackageType": "APPL" if app else "BNDL",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": version,
    }
    if icon:
        strings["CFBundleIconFile"] = "icon"
    for key in info:
        if key in strings or key in ("CFBundleIconFile", "NSHighResolutionCapable"):
            fail(key + " is set by juce_app")
    if app:
        more = "    <key>NSHighResolutionCapable</key><true/>\n" + more
    return """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
{strings}{more}</dict>
</plist>
""".format(
        more = more,
        strings = "".join([
            "    <key>%s</key><string>%s</string>\n" % (_escape(key), _escape(value))
            for key, value in (strings | info).items()
        ]),
    )
