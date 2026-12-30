"""Copies API signature files without the API that a release did not turn on.

usage: released-api.py FLAGS OVERRIDES OUTPUT_DIRECTORY SIGNATURE_FILE...

The files list API still in development too, each item under the name of a
flag. FLAGS names those that the release turned on, one to a line. OVERRIDES
is a file of methods to add, which says itself how it is laid out.
"""
import pathlib
import re
import sys

FLAG = re.compile(r'@FlaggedApi\("([^"]+)"\) ')
CLASS = re.compile(r"  \S.* (?:class|interface|enum|@interface) ([\w.]+).*\{$")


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


def read_overrides(path):
    methods = {}
    for line in open(path):
        if line.startswith("    "):
            methods[name].append(line)
        elif line.strip() and not line.startswith("#"):
            name = line.strip()
            methods[name] = []
    return methods


def copy(lines, on, overrides):
    dropped = set()  # Classes left out of this package.
    dropping = False  # Whether the lines are inside such a class.
    for line in lines:
        if line.startswith("package "):
            package = line.split()[-2]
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
            if name:
                yield from overrides.get(f"{package}.{name.group(1)}", [])
        if line == "  }\n":
            dropping = False


def main(flags, overrides, output, *files):
    on = set(pathlib.Path(flags).read_text().split())
    for number, path in enumerate(files):
        with open(path) as source, open(pathlib.Path(output, f"{number}.txt"), "w") as target:
            target.writelines(copy(source, on, read_overrides(overrides)))


main(*sys.argv[1:])
