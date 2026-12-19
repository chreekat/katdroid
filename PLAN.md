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
- Building from source what an app's build takes from Maven: Gradle's
  plugins, R8, Kotlin, AndroidX, metalava. They are Java programs under
  free licenses that anyone can fetch, and nothing built here keeps a
  reference to them.
- The emulator and system images.

## Design

An overlay on nixpkgs, not a fork and not a toolchain of our own: nixpkgs
already knows how to build LLVM, wrap a compiler and cross-compile GHC, and
fixes made as an overlay can be offered upstream as they are.

The flake pins nixpkgs and gives the overlay and what it builds: the C
compiler, a program linked with it, GHC.

The Java side (milestones 3 to 5) has nothing in nixpkgs to repair, so it
is new derivations. Each piece is built straight from the AOSP repository
that holds it, as bionic's sysroot is, never by AOSP's build system.

## Alternatives

- **Hold Google's NDK back from the cache**, pushing everything else. Works
  today, but whoever pulls must fetch the NDK from Google first, and
  nothing becomes free.
- **Point GHC at a compiler found on `PATH`.** The same arrangement, done
  by patching GHC's settings.
- **Pin nixpkgs from before July 2024**, when the target last built. Caps
  LLVM and GHC at old versions.
- **Rebuild all of AOSP.** Far too heavy, and not free of prebuilts.
- **`android.jar` from AOSP's `prebuilts/sdk`.** Already built, in git,
  but Google's binary, under the SDK license by the notice beside it.
- **`android.jar` compiled from the framework's real source.** What Google
  does; it pulls in most of AOSP. The API text holds all a stub needs.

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
5. The stubs' symbols checked against a reference. Done. Compared once by
   hand with Google's NDK r27 for the same API level, 35: the four
   libraries export the same symbols as the NDK's and the startup objects
   define the same. The NDK is unfree, so the check that stays,
   `nix flake check`, compares with the older libraries nixpkgs takes as
   binaries from AOSP.
6. A program and a Haskell library run on a phone. Done, from a shell on a
   Pixel 6a (Android 17, API 37): `hello` prints its greeting, and a C
   program that loads `.#haskell-library` gets 42 from `katdroid_answer`.
   Not yet from inside an APK.

Demo: the closure of `.#ghc` holds no binary that was not built here or in
nixpkgs from source.

### 3. `android.jar` from source

What an app is compiled against: stub classes for the platform's API, and
the platform's resources. Google builds it within a full AOSP build.

The route: AOSP keeps the API as text (`api/current.txt` in
`frameworks/base`, `libcore` and each module), and since Android 14 builds
its own stubs from that text with metalava. So: API text, to stub sources
with metalava, to classes with `javac`; resources compiled from
`frameworks/base/core/res` with aapt2. Metalava and, for now, aapt2 come as
jars from Google's Maven repository, both under Apache 2.0.

The test app is built without Gradle (aapt2, `javac`, d8, a signer), so
that this milestone needs no SDK directory and no Maven mirror in Nix.

1. A test app: one activity that shows what `katdroid_answer` returns,
   built in Nix against Google's `android.jar`, which stays out of the
   cache. It runs on a phone, which is also the first Haskell from inside
   an APK.
2. Stub classes from the API text. Checked by listing every class and
   member of ours and of Google's jar for the same API level.
3. The platform's resources, compiled and added to the jar. Checked by
   comparing resource names and ids with Google's.
4. The test app builds against our jar alone, and runs on the phone.

Not known yet: whether all the API text is in the source repositories (the
merged file in `prebuilts/sdk` sits beside a notice with the SDK license);
how hard it is to compile stubs of `java.lang` with a stock `javac`; what
of Soong's preprocessing the resources need.

Demo: the test app on a phone, built with nothing of Google's SDK.

### 4. The build tools from source

1. aapt2 from AOSP's source, in place of the Maven binary. android-sdk-tools
   (lzhiyong) builds it with CMake, without Soong.
2. zipalign and aidl likewise; `core-lambda-stubs.jar`.
3. `android.jar` and the test app rebuilt with these.

apksigner and adb are built from source in nixpkgs already. d8 is R8, a
Java program; see non-goals.

Demo: the closure of the test app's build holds no native binary built by
Google.

### 5. An SDK directory for Gradle

What an ordinary app needs: the Android Gradle plugin reads an SDK
directory (`ANDROID_HOME`), and wants more in it than `android.jar`.

1. Google's SDK directory pared down until the plugin refuses to build an
   app: what is left is the list of what to provide.
2. That directory assembled from what milestones 3 and 4 build, plus
   whatever the list adds (`core-for-system-modules.jar`,
   `framework.aidl` and the package descriptions are likely).
3. An app with Kotlin, Compose and a native library builds with it through
   Gradle.

Demo: an existing Gradle project builds after pointing `ANDROID_HOME` at
katdroid's directory.
