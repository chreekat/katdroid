# Fails unless two APKs have the same files in them, but for what depends on how
# an APK is put together, and a phone with pages of 16 KB can load the native
# libraries of the second: they are either compressed, for the phone to unpack
# first, or where it can map them.
#
# usage: python3 same-app.py APK APK
import struct
import sys
import zipfile


def contents(path):
    apk = zipfile.ZipFile(path)
    return {
        name: apk.read(name)
        for name in apk.namelist()
        if not name.startswith("META-INF/") or name.startswith("META-INF/services/")
        # aapt2 writes these anew. What they say is for aapt2 to compare.
        if name not in ("AndroidManifest.xml", "resources.arsc") and not name.endswith(".xml")
    }


first, second = map(contents, sys.argv[1:])
differing = sorted(
    name for name in first.keys() | second.keys() if first.get(name) != second.get(name)
)
if differing:
    sys.exit(f"not the same in both: {differing}")

libraries = 0
with open(sys.argv[2], "rb") as apk:
    for info in zipfile.ZipFile(sys.argv[2]).infolist():
        if info.filename.endswith(".so"):
            libraries += 1
            apk.seek(info.header_offset + 26)
            start = info.header_offset + 30 + sum(struct.unpack("<HH", apk.read(4)))
            if info.compress_type == zipfile.ZIP_STORED and start % 0x4000:
                sys.exit(f"{info.filename} cannot be mapped with pages of 16 KB")
assert libraries
