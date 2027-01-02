# What Gradle, CMake and ndk-build look for under ANDROID_NDK_HOME, with
# nothing of Google's NDK. Its build systems are AOSP's; the rest is from
# ./sysroot.nix, ./runtimes.nix and nixpkgs, whose clang, lld and LLVM these are.
{
  lib,
  stdenvNoCC,
  callPackage,
  fetchgit,
  runCommand,
  writeText,
  bash,
  gnumake,
  lld_21,
  llvm_21,
  llvmPackages_21,
  python3,
  # ../bionic.nix.
  bionic,
}:
let
  # The release whose build systems these are, and whose clang is the same as
  # ours but for its last number.
  major = "29";
  # Google's numbers each build of its own; 0 is for one that is not.
  version = "${major}.0.0";
  source = fetchgit {
    url = "https://android.googlesource.com/platform/ndk";
    # The branch ndk-r29-release.
    rev = "3bf85000c46cf214d551b7b810f71959cb647df8";
    hash = "sha256-p/vCa+rXH0bEzKzuv+soAwBeacQ+m3+1hgqWDS65/iE=";
    sparseCheckout = [
      "/NOTICE"
      "/build/"
      "/meta/"
      "/sources/android/"
      "/wrap.sh/"
    ];
    nonConeMode = true;
  };

  abi = "arm64-v8a";
  triple = "aarch64-linux-android";
  apiLevels = lib.range 21 36;

  clang = llvmPackages_21.clang-unwrapped;
  sysroot = callPackage ./sysroot.nix {
    inherit
      clang
      bionic
      apiLevels
      triple
      ;
    versionHeader = writeText "ndk-version.h" ''
      #pragma once
      #define __ANDROID_NDK__ 1
      #define __NDK_MAJOR__ ${major}
      #define __NDK_MINOR__ 0
      #define __NDK_BETA__ 0
      #define __NDK_BUILD__ 0
      #define __NDK_CANARY__ 0
    '';
  };

  # Clang finds its libraries and the sysroot from where its own file is, so
  # that is a copy.
  installTools = ''
    mkdir -p $tools/bin $tools/lib/clang
    cp ${clang}/bin/clang-21 $tools/bin
    for name in clang clang++ clang-cpp; do ln -s clang-21 $tools/bin/$name; done
    ln -s ${llvm_21}/bin/llvm-* ${lld_21}/bin/{lld,ld.lld} $tools/bin
    ln -s ld.lld $tools/bin/ld
    cp -r --no-preserve=mode ${clang.lib}/lib/clang/21 $tools/lib/clang
    # nixpkgs leaves both of these to its wrapper, which is for its own libraries.
    for name in clang clang++; do
      cat > $tools/bin/$name.cfg <<END
    -resource-dir=<CFGDIR>/../lib/clang/21
    -Wl,--dynamic-linker=/system/bin/linker64
    END
    done
  '';
  runtimes = callPackage ./runtimes.nix {
    inherit triple;
    apiLevel = lib.head apiLevels;
    toolchain = runCommand "android-ndk-toolchain" { } ''
      tools=$out
      ${installTools}
      ln -s ${sysroot} $out/sysroot
    '';
  };
in
stdenvNoCC.mkDerivation {
  pname = "android-ndk";
  inherit version;

  dontUnpack = true;
  # For the scripts.
  buildInputs = [
    bash
    python3
  ];
  nativeBuildInputs = [ python3 ];

  installPhase = ''
    mkdir -p $out/meta $out/NOTICES
    cp -r --no-preserve=ownership ${source}/{build,sources,wrap.sh} $out
    chmod -R u+w $out
    cp ${source}/NOTICE $out/NOTICES/ndk
    rm $out/build/*.cmd $out/build/test_*.py $out/build/__init__.py
    # Leaves the architectures that the directory has nothing for.
    (cd $out/build/core/toolchains && ls | grep -v '^${triple}-clang$' | xargs rm -r)
    python3 -I ${./metadata.py} ${source} $out ${abi} \
      ${toString (lib.head apiLevels)} ${toString (lib.last apiLevels)} \
      ${lib.escapeShellArg (
        builtins.toJSON (lib.mapAttrs (_: library: library.apiLevel) sysroot.libraries)
      )}
    cat > $out/build/core/version.mk <<END
    NDK_MAJOR := ${major}
    NDK_MINOR := 0
    NDK_BETA := 0
    NDK_CANARY := false
    END
    for language in ASM C CXX; do
      echo "set(CMAKE_''${language}_COMPILER_VERSION ${clang.version})"
    done > $out/build/cmake/compiler_id.cmake
    cat > $out/source.properties <<END
    Pkg.Desc = Android NDK
    Pkg.Revision = ${version}
    Pkg.BaseRevision = ${version}
    Pkg.ReleaseName = r${major}
    END
    cat > $out/ndk-build <<END
    #!/bin/sh
    exec "\$(dirname "\$0")/build/ndk-build" "\$@"
    END
    chmod +x $out/ndk-build

    mkdir -p $out/prebuilt/linux-x86_64/bin
    ln -s ${lib.getExe gnumake} $out/prebuilt/linux-x86_64/bin/make

    tools=$out/toolchains/llvm/prebuilt/linux-x86_64
    ${installTools}
    mkdir -p $tools/python3/bin
    ln -s ${lib.getExe python3} $tools/python3/bin/python3
    for part in ${sysroot}/usr:sysroot ${sysroot}/NOTICES:. ${runtimes}/sysroot:. ${runtimes}/lib:. ${runtimes}/NOTICES:.; do
      mkdir -p $tools/''${part#*:}
      cp -r --no-preserve=mode ''${part%:*} $tools/''${part#*:}
    done
    mv $tools/NOTICES/* $out/NOTICES
    rmdir $tools/NOTICES

    # Gradle's plugin takes the directory for broken unless each architecture
    # that meta/abis.json names has these.
    for other in arm-linux-androideabi i686-linux-android x86_64-linux-android; do
      mkdir $tools/sysroot/usr/lib/$other
      echo "readydroid's NDK has nothing for $other yet" > $tools/sysroot/usr/lib/$other/libc++_shared.so
    done

    for level in ${toString apiLevels}; do
      libraries=$tools/sysroot/usr/lib/${triple}/$level
      # Clang asks for the C++ library by the name it has elsewhere.
      echo 'INPUT(-lc++_shared)' > $libraries/libc++.so
      echo 'INPUT(-lc++_static -lc++abi)' > $libraries/libc++.a
      for name in clang clang++; do
        cat > $tools/bin/${triple}$level-$name <<END
    #!/bin/sh
    # Clang gives the target itself when it calls itself so.
    [ "\$1" = -cc1 ] || set -- --target=${triple}$level "\$@"
    exec "\$(dirname "\$0")/$name" "\$@"
    END
        chmod +x $tools/bin/${triple}$level-$name
      done
    done
  '';
  # What is for the phone is not this machine's to strip.
  dontStrip = true;
  dontPatchELF = true;

  passthru = { inherit clang sysroot runtimes; };

  meta = {
    description = "The directory that native code for Android is built with, without Google's NDK";
    homepage = "https://android.googlesource.com/platform/ndk/";
    license = lib.unique (sysroot.meta.license ++ runtimes.meta.license);
    platforms = [ "x86_64-linux" ];
  };
}
