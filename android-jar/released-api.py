"""Copies API signature files without the API that a release did not turn on.

usage: released-api.py ACONFIG_DIRECTORY RELEASE,... OUTPUT_DIRECTORY SIGNATURE_FILE...

The files list API still in development too, each item under the name of a
flag. Whether a release turned a flag on is in AOSP's build/release, one
directory for each release; what a release says holds in those after it until
one of them says otherwise. A flag that none of them mentions is off.
"""
import pathlib
import re
import sys

FLAG = re.compile(r'@FlaggedApi\("([^"]+)"\) ')
CLASS = re.compile(r"  \S.* (?:class|interface|enum|@interface) ([\w.]+).*\{$")


def field(name, text):
    return re.search(rf'\b{name}\s*:\s*"?([\w.]+)', text).group(1)


def turned_on(aconfig, releases):
    flags = {}
    for release in releases:
        for path in (aconfig / release).rglob("*.textproto"):
            for block in re.findall(r"flag_value\s*:?\s*\{(.*?)\}", path.read_text(), re.S):
                flags[f"{field('package', block)}.{field('name', block)}"] = (
                    field("state", block),
                    field("permission", block),
                )
    return {flag for flag, value in flags.items() if value == ("ENABLED", "READ_ONLY")}


def released(line, on):
    """The line as released, or None if the item it declares was not."""
    flag = FLAG.search(line)
    if flag is None:
        return line
    if flag.group(1) not in on:
        # Nothing is new and deprecated at once: the flag is for the
        # deprecation of an item that was there before.
        if "@Deprecated " not in line:
            return None
        line = line.replace("@Deprecated ", "")
    return FLAG.sub("", line)


def copy(lines, on):
    dropped = set()  # Classes left out of this package.
    dropping = False  # Whether the lines are inside such a class.
    for line in lines:
        if line.startswith("package "):
            dropped = set()
        if name := CLASS.match(line):
            # Nested classes are listed beside their outer class, after it.
            outer = name.group(1).rpartition(".")[0]
            line = None if outer in dropped else released(line, on)
            if line is None:
                dropped.add(name.group(1))
                dropping = True
        elif not dropping:
            line = released(line, on)
        if line is not None and not dropping:
            yield line
        if line == "  }\n":
            dropping = False


def main(aconfig, releases, output, *files):
    on = turned_on(pathlib.Path(aconfig), releases.split(","))
    for number, path in enumerate(files):
        with open(path) as source, open(pathlib.Path(output, f"{number}.txt"), "w") as target:
            target.writelines(copy(source, on))


main(*sys.argv[1:])
