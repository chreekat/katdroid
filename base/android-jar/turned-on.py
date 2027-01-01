"""Lists the flags that a release turned on for good, one to a line.

usage: turned-on.py ACONFIG_DIRECTORY RELEASE...

The directory is `aconfig` in AOSP's build/release, which has one inside it
for each release. What a release says holds in those named after it until one
of them says otherwise. A flag that none of them mentions is off.
"""
import pathlib
import re
import sys


def field(name, text):
    return re.search(rf'\b{name}\s*:\s*"?([\w.]+)', text).group(1)


aconfig, *releases = sys.argv[1:]
flags = {}
for release in releases:
    for path in pathlib.Path(aconfig, release).rglob("*.textproto"):
        for block in re.findall(r"flag_value\s*:?\s*\{(.*?)\}", path.read_text(), re.S):
            flags[f"{field('package', block)}.{field('name', block)}"] = (
                field("state", block),
                field("permission", block),
            )
for flag, value in sorted(flags.items()):
    if value == ("ENABLED", "READ_ONLY"):
        print(flag)
