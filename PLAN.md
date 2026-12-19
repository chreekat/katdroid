# Plan

## Context

Building an Android app takes Google's SDK and NDK. Their source is free
(Apache, BSD, LLVM), but the binaries Google publishes come under the
Android SDK License Agreement, which forbids passing them on. So a toolchain
built on them cannot go in a public binary cache, and anything that keeps a
reference to them, such as a GHC that cross-compiles to Android, cannot
either.

Nobody ships a maintained toolchain built from source:

- Rebuilds of all of AOSP (android-rebuilds, SDK-Rebuilds, android-libre)
  need 100 to 160 GB and still start from Google's prebuilt compilers.
- Debian builds single tools by hand and stopped at API 23 for `android.jar`.
- nixpkgs has a target that builds clang and its runtimes from source,
  `pkgsCross.aarch64-android`, but it takes bionic as binaries from AOSP's
  git (`bionic-prebuilt`) and has not built since July 2024 (nixpkgs issues
  380604, 431479, 269077).
- Every GHC for Android (haskell.nix, Termux, Hatter, simplex-chat) is built
  on Google's NDK.

Two small projects of 2026 (minimal-android-ndk.cpp, Nakagawa-Recomp pull
request 2316) show that the part of bionic a compiler needs, its headers,
link-time stubs and startup objects, can be built from bionic's source
without AOSP's build system.

## Goals

- A cross toolchain for aarch64 Android, as Nix derivations, in which
  everything is built from source under a free license, so that all of it
  can sit in a public cache.
- A GHC that cross-compiles to Android on that toolchain.
- Usable from another flake as an overlay or as packages.

## Non-goals

- Building Android itself, or bionic's real `libc.so`: the phone brings its
  own.
- Other hosts than x86_64 Linux, other targets than aarch64, for now.
- Legal advice on what Google's license allows.

## Design

An overlay on nixpkgs, not a fork and not a toolchain of our own: nixpkgs
already knows how to build LLVM, wrap a compiler and cross-compile GHC, and
fixes made as an overlay can be offered upstream as they are.

The flake pins nixpkgs and gives the overlay and what it builds: the C
compiler, a program linked with it, GHC.

## Alternatives

- **Hold Google's NDK back from the cache**, pushing everything else. Works
  today, but whoever pulls must fetch the NDK from Google first, and
  nothing becomes free.
- **Point GHC at a compiler found on `PATH`.** The same arrangement, done
  by patching GHC's settings.
- **Pin nixpkgs from before July 2024**, when the target last built. Caps
  LLVM and GHC at old versions.
- **Rebuild all of AOSP.** Far too heavy, and not free of prebuilts.

## Milestones

### 1. The nixpkgs target builds

1. The C toolchain builds: compiler-rt, libunwind, libc++ for Android.
   Done; `overlay.nix` holds the repairs.
2. `hello` builds and its ELF header names bionic's linker. Done.
3. GHC builds. Done.
4. A Haskell shared library builds and exports a C function. Done:
   `.#haskell-library`.
5. That library needs nothing an APK cannot carry, which takes only names
   that end in `.so`. Done: libunwind is static, as in the NDK.

Demo: `nix build .#ghc`, and the result's closure holds nothing unfree.

### 2. Bionic's sysroot from source

1. Headers from bionic's source, with the kernel's as bionic keeps them.
   Done.
2. Stub `libc.so`, `libm.so`, `libdl.so`, `liblog.so` generated from
   bionic's symbol maps by AOSP's `ndkstubgen`. Done.
3. Startup objects compiled from bionic's source. Done.
4. The toolchain and GHC of milestone 1 rebuilt on it. Done: `bionic.nix`
   is the libc of everything the flake builds.
5. The stubs' symbols compared with the NDK's, as a check that stays. So
   far compared once by hand with nixpkgs' prebuilt libraries for API 30:
   all of theirs are in ours but libc's `strtoq` and `strtouq`.
6. A program and a Haskell library run on a phone. Done, from a shell on a
   Pixel 6a (Android 17, API 37): `hello` prints its greeting, and a C
   program that loads `.#haskell-library` gets 42 from `katdroid_answer`.
   Not yet from inside an APK.

Demo: the closure of `.#ghc` holds no binary that was not built here or in
nixpkgs from source.

### 3. The Java side

`android.jar` and the build tools (aapt2, zipalign, d8) from source. No
good route is known yet; to be planned when milestone 2 stands.
