"""Says what the NDK directory is for: writes meta/, and the same for
ndk-build and CMake, from the lists in the NDK's source.

usage: metadata.py NDK-SOURCE OUTPUT ABI OLDEST-API-LEVEL NEWEST-API-LEVEL LIBRARIES

LIBRARIES is JSON: each library's name and the first API level that has it.
"""

import json
import pathlib
import sys


def main(source, output, abi, oldest, newest, libraries):
    source, output = pathlib.Path(source), pathlib.Path(output)
    oldest, newest = int(oldest), int(newest)

    def write(name, data, variables):
        (output / f"meta/{name}.json").write_text(json.dumps(data, indent=2))
        (output / f"build/core/{name}.mk").write_text(
            "".join(f"{key} := {value}\n" for key, value in variables.items())
        )
        (output / f"build/cmake/{name}.cmake").write_text(
            "".join(
                f'set({key} "{str(value).replace(" ", ";")}")\n'
                for key, value in variables.items()
            )
        )

    # Gradle's plugin, up to 8.0, takes each that Android's apps are for to be
    # here. It builds for those that are default.
    abis = json.loads((source / "meta/abis.json").read_text())
    del abis["riscv64"]
    for name in abis:
        abis[name] |= {"default": name == abi, "min_os_version": oldest}
    about = abis[abi]
    write(
        "abis",
        abis,
        {
            "NDK_DEFAULT_ABIS": abi,
            "NDK_DEPRECATED_ABIS": "",
            "NDK_KNOWN_DEVICE_ABI32S": "",
            "NDK_KNOWN_DEVICE_ABI64S": abi,
            "NDK_KNOWN_DEVICE_ABIS": abi,
            f"NDK_ABI_{abi}_PROC": about["proc"],
            f"NDK_ABI_{abi}_ARCH": about["arch"],
            f"NDK_ABI_{abi}_TRIPLE": about["triple"],
            f"NDK_ABI_{abi}_LLVM_TRIPLE": about["llvm_triple"],
            f"NDK_ABI_{abi}_MIN_OS_VERSION": oldest,
            f"NDK_PROC_{about['proc']}_ABI": abi,
            f"NDK_ARCH_{about['arch']}_ABI": abi,
        },
    )

    platforms = json.loads((source / "meta/platforms.json").read_text())
    platforms |= {"min": oldest, "max": newest}
    platforms["aliases"]["Baklava"] = 36
    write(
        "platforms",
        platforms,
        {"NDK_MIN_PLATFORM_LEVEL": oldest, "NDK_MAX_PLATFORM_LEVEL": newest}
        | {
            f"NDK_PLATFORM_ALIAS_{name}": f"android-{level}"
            for name, level in platforms["aliases"].items()
        },
    )

    levels = {f"{name}.so": str(level) for name, level in json.loads(libraries).items()}
    write("system_libs", levels, {"NDK_SYSTEM_LIBS": " ".join(sorted(levels))})


main(*sys.argv[1:])
