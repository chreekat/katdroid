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

- All it takes to build an Android app for aarch64, as Nix derivations,
  with nothing in it that may not be passed on, so that all of it can sit
  in a public cache.
- A GHC that cross-compiles to Android on that toolchain.
- Usable from another flake as an overlay or as packages.
- The base, a toolchain for apps in any language, stands without Haskell,
  which is a layer on it.
- Usable without Nix by who packages it for a distribution.
- Apps made with it can go on the Play Store.

## Non-goals

- Building Android itself, or bionic's real `libc.so`: the phone brings its
  own.
- Other hosts than x86_64 Linux, other targets than aarch64, for now.
- Legal advice on what Google's license allows.
- Building from source what can be had as a binary under a free license:
  aapt2, and what an app's build takes from Maven (Gradle's plugins, R8,
  Kotlin, AndroidX, metalava). Source is the means where Google's binary
  may not be passed on, as with the NDK and `android.jar`; building the
  rest from source, and reproducibly, can come later.
- The emulator and system images.

## Design

An overlay on nixpkgs, not a fork and not a toolchain of our own: nixpkgs
already knows how to build LLVM, wrap a compiler and cross-compile GHC, and
fixes made as an overlay can be offered upstream as they are.

The flake pins nixpkgs and gives the overlay and what it builds: the C
compiler, a program linked with it, GHC.

The base, in `base/`, gives two directories laid out as Google's are, an SDK
for `ANDROID_HOME` and an NDK for `ANDROID_NDK_HOME`. That layout is the
whole of its interface: what is built on it, the Haskell layer in `haskell/`
included, uses it as it would Google's. Building and signing an APK, running
it, and the licenses an app shows are for whoever uses the base.

Nothing of Google's SDK is used, to compare with either: section 3.2 of its
license forbids using it "to develop another SDK". What shows that ours is
right is that apps build with it and run.

Each layer is checked without the other and without a phone.
`bin/base-check` builds from a copy of the sources that lacks `haskell/`. It
runs C for the phone in an emulator, and compiles an app with the SDK
directory as Gradle would. `bin/haskell-check` has nothing of the base: it
runs the layer's Haskell, C and Java on this machine's Java VM, with
stand-ins for what they take of Android's classes. What is left for a phone
is what only Android shows.

The Java side (milestones 3 and 4) has nothing in nixpkgs to repair, so it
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
   Done; `base/overlay.nix` holds the repairs.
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
4. The toolchain and GHC of milestone 1 rebuilt on it. Done: `base/bionic.nix`
   is the libc of everything the flake builds.
5. The stubs' symbols checked against a reference. Done. Compared once by
   hand with Google's NDK r27 for the same API level, 35: the four
   libraries export the same symbols as the NDK's and the startup objects
   define the same. The NDK is unfree, so the check that stays,
   `nix flake check`, compares with the older libraries nixpkgs takes as
   binaries from AOSP.
6. A program and a Haskell library run on a phone. Done, from a shell on a
   Pixel 6a (Android 17, API 37): `hello` prints its greeting, and a C
   program that loads `.#haskell-library` gets 42 from `readydroid_answer`.
   And from inside an APK: see milestone 3.

Demo: the closure of `.#ghc` holds no binary that was not built here or in
nixpkgs from source.

### 3. `android.jar` from source

What an app is compiled against: stub classes for the platform's API, and
the platform's resources. Google builds it within a full AOSP build.

The route: AOSP keeps the API as text (`api/current.txt` in
`frameworks/base`, `libcore` and each module), and since Android 14 builds
its own stubs from that text with metalava. So: API text, to stub sources
with metalava, to classes with `javac`; resources compiled from
`frameworks/base/core/res` with aapt2. Metalava and aapt2 come as
jars from Google's Maven repository, both under Apache 2.0.

The test app is built without Gradle (aapt2, `javac`, d8, a signer), so
that this milestone needs no SDK directory and no Maven mirror in Nix.

1. A test app: one activity that shows what `readydroid_answer` returns,
   built in Nix. Done: `.#test-app` runs on the same phone and shows
   `readydroid_answer(0) = 42`.
2. Stub classes from the API text. Done.
3. The platform's resources, compiled and added to the jar. Done:
   `.#android-jar`.
4. The test app builds against our jar alone, and runs on the phone. Done:
   `bin/phone-check` saw it show `readydroid_answer(0) = 42` on the Pixel 6a.

The text is taken from the release that is the API level, whichever release
bionic comes from: `android-16.0.0_r2` is 36, `android-17.0.0_r1` is 37. It
also lists API that the release did not turn on, which `build/release` tells
apart. What differs between the two is in `base/android-jar/releases.nix`.

Demo: the test app on a phone, built with nothing of Google's SDK.

### 4. An SDK directory for Gradle

What an ordinary app needs: the Android Gradle plugin reads an SDK
directory (`ANDROID_HOME`), and wants more in it than `android.jar`.

1. Google's SDK directory pared down until the plugin refuses to build an
   app: what is left is the list of what to provide. Done. Of the platform:
   `android.jar`, `core-for-system-modules.jar`, `build.prop` and the
   package's description. Of the build tools: `core-lambda-stubs.jar` and
   the descriptions, and every tool must be there, though only aapt2 is run.
   `framework.aidl` and aidl are only asked for by an app with `.aidl` files.
2. That directory assembled from milestone 3's `android.jar`, plus what the
   list adds. Done: `.#android-sdk`, which `.#gradle-app` builds with. Its
   zipalign, aapt, split-select and dexdump only say that they are missing.
3. An app with Kotlin, Compose and a native library builds with it through
   Gradle, and runs on the phone. Done: `.#gradle-app`, which
   `bin/phone-check` saw show the same answer.

Demo: an existing Gradle project builds after pointing `ANDROID_HOME` at
readydroid's directory.

### 5. What a Haskell app needs

An app in Haskell is more than one file: it uses packages from Hackage,
some of which run Template Haskell while they compile, and it calls Android
as well as being called.

1. Template Haskell runs when GHC compiles for the phone. Its splices are
   code for the phone, so an emulator runs them, with Android's real libc
   and linker: bionic's stubs hold no code, and building the real ones is
   not a goal. AOSP publishes them built, under free licenses. Done: the
   check `haskell-packages` has a splice say which machine it runs on.
2. Packages from Hackage build with nixpkgs' `haskellPackages`, `vector`,
   `aeson` and `direct-sqlite` among them. Done: the same check runs a
   program that uses all three, in the emulator.
3. Haskell calls Android's API through JNI, and Android calls back into
   Haskell. Done: `haskell/app/haskell/JNI.hs`, which step 4's app uses on the phone.
4. An app keeps data in SQLite and shows a GPS position, both from Haskell.
   Done: `bin/phone-check` saw `.#gps-app` show positions on the phone and
   find them again after a restart. They came from Android's network and
   fused providers. None from the GPS provider was seen, outside either,
   though the app asks every provider: it shows only the newest position,
   so one from another provider may have replaced it at once.

Demo: that app on a phone.

### 6. An edit runs on the phone at once

From a one-line edit to an APK took Nix 30 to 37 s, for an app of a few
hundred lines. What ghcid gives other Haskell is wanted here too: a change
runs a second or two after it is saved.

GHC's interpreter can run in another process than GHC. So a development
build is an app with that interpreter in it, and ghcid sends it the app's
Haskell after each save. The GHC is the workstation's own, using the
libraries for the phone, as the one that cross-compiles has no GHCi.

1. An app's Haskell is the same source for a release, compiled, and for
   development, interpreted; what must be compiled in both, as GHC's
   interpreter cannot export functions, is readydroid's. Done: `haskell/app/`, which
   the GPS app of milestone 5 is made with.
2. After a save, ghcid has the new code run in the development build. Done:
   the check `feedback-loop` edits an app that uses SQLite and Template
   Haskell, in the emulator.
3. Only adb can hand code to a development build, and a release cannot be
   handed any. A development build listens from its start until the first
   GHCi connects, under a name that no other machine reaches, and turns away
   whoever is not adb; for another GHCi it is started again. Done: the same
   check looks at what the development build listens on, before and after
   GHCi connects, and for the interpreter in a release.
4. GHCi cannot use up the workstation's memory. One was once seen to grow to
   13 GB. The cause is unknown: neither killed sessions nor a hundred edits
   in a row on the phone brought it back, and GHC stayed under 400 MB. So
   GHC is stopped at a limit, 4 GB unless told otherwise, with a message
   that says so, and it ends with ghcid. Done: the same check has it reach a
   lower limit, and kills ghcid.
5. Where interpreted code is too slow, a compiled app is on the phone
   sooner than Nix can build one: `.#gps-quick` keeps what GHC made. Done:
   `bin/phone-check` edits the GPS app, and on the Pixel 6a the edit ran 6 s
   later.
6. The loop goes on if GHC or the app dies. ghcid is chreekat's fork, which
   starts GHCi anew at the next save, and an app serves one GHCi, so the app
   is started anew with it. Done: the check `feedback-loop` kills GHC and
   saves an edit, in the emulator, and `bin/phone-check` did the same on the
   phone. That the app may die too was tried by hand, not on the phone.
7. The GPS app runs its edits on the phone, by `.#gps-ghcid`. Done:
   `bin/phone-check` saw a hundred in a row run there, each within a second
   of its save. The first start takes about 25 s.

Demo: `nix run .#gps-ghcid test/gps/haskell`, then save an edit.

### 7. An app can be what chartta is

chartta draws a MapLibre map in a style it carries itself, letters
included. It has an icon and a theme for day and night. A service in the
foreground, with a notification, follows the phone's position while the
activity is gone. So an app made with `haskell/app/` needs more than one activity's
Haskell and a manifest.

1. An app has resources, assets and Android libraries (.aar) of its own.
   Done: `.#map-app`, which MapLibre draws a map for from the APK alone, did
   so on the phone.
2. The Haskell belongs to the app's process, not to an activity: a service
   reaches it with no activity there, and what the app keeps outlives both.
   Done: the GPS app logged positions on the phone with its activity out of
   sight and the screen off.
3. New code from ghcid takes the place of the old without stopping the
   service. The old is told that its time is over, which is another event
   than an activity's end; the new is told which activities and services
   there are, and in what state. Java's calls to a listener that the old
   code made do not reach the new. Done: the same service ran on through
   the edits of milestone 6 on the phone.
4. Android asks some things and waits for the answer, such as whether a
   touch was used, and wants its views used from its main thread alone.
   Haskell answers, and hands work to that thread. Done: a touch on the GPS
   app stopped and started its following of the phone.
5. Another app on the phone cannot hand code to a development build. Done:
   one tried on the phone, and Android refused it. So the phone has not
   shown the development build itself turning anyone away.

Each is a part of `bin/phone-check`.

Demo: the GPS app goes on in the dark, and the map is there.

chartta gets its map the first of these three ways, which its author chose
on 2026-12-31:

- MapLibre's library for Android, called from Haskell through JNI. It is
  what `.#map-app` does. Nix builds the APK alone, 12 MB of it, and the
  versions of the 43 libraries it takes are in a file of ours. readydroid does
  not merge the libraries' manifests into the app's: it prints what they ask
  for, and the app's own manifest must say it. MapLibre's calls into the app
  each need a few lines of Java.
- The same library, but Gradle builds the APK, with the Haskell in it as
  `.#gradle-app` has it. Gradle merges manifests and finds versions, and
  Kotlin and Compose are there to be used. Fast feedback would need work, as
  the development build is made by Nix alone, and Gradle takes longer.
- MapLibre's C API, `maplibre-native-ffi`, which the Flutter package that
  chartta uses today is built on, so it is the engine's interface that
  chartta knows. Haskell calls it with no Java between, and the same code
  could probably draw a map on a desktop, for tests. The app would have to
  make the surface, run the loop that draws, and turn touches into moves of
  the map itself. Its authors say that any release may break it until
  version 1. Not tried here.

In all three, MapLibre's native code is a binary that its authors built, not
readydroid.

What chartta asks of its map, and what is known of it:

- Gestures of its own choosing: pan and pinch, rotation only at times, a tap,
  and a drag that draws a box. MapLibre's Android library can turn each of
  its gestures off, but the rules for when, and the box, are chartta's to
  write in every one of the ways.
- Maps in PMTiles archives in the phone's storage. The library opens one
  there: `.#map-app` draws chartta's small OpenStreetMap archive, the world
  at zooms 0 and 1.
- Symbols that are not MapLibre's, about sixty for a route of twenty
  waypoints: a symbol and a label each, a chevron on each leg, and the
  phone's own position. They can be layers of the map, which MapLibre draws,
  or views of Android's over it that Haskell moves with the camera.
  `.#map-app` does both, and `bin/phone-check` moves its map slowly and by
  fast swipes.

On the Pixel 6a at 60 Hz, where a frame has 16.7 ms, the sixty took this of
Haskell's time for each move of the map:

|                    | median, ms | most, ms |
|--------------------|------------|----------|
| views, compiled    | 3 to 7     | 13       |
| views, interpreted | 5 to 8     | 15       |
| layers, either     | under 0.1  | 0.1      |

Compiled code is little faster, so most of the time is probably in the calls
to Java, for which JNI.hs looks up each method by name; the two were not
timed apart.

Views also come apart from the map. A film of both kinds on top of each
other had them within 1 px in a slow move and in one of two swipes. In the
other swipe the views ran ahead of the map for 0.3 to 0.4 s, by up to 214 px
compiled and 271 px interpreted. So it is not for want of speed; it may be
that the map reaches the screen a frame after the views. Two swipes of each
build are too few to say how often it happens, and the first frames of each
swipe could not be measured.

MapLibre took 12 to 16 ms for a frame at the median, whichever kind there
was, close to the 16.7 that a frame has, and a walker's map has far more to
draw than this one. Of the frames looked at, one took more than 25 ms to be
replaced on the screen. Those were the last 127 of each move, some 2 s of
the slow ones' 5, and a gap of 300 ms or more was taken for the map at rest,
so a real freeze would not have been counted.

So with MapLibre's Android library, a symbol that must stay in its place on
the map is to be a layer of it. Views suit what may float. With the C API
the app draws the map itself, and might keep views in step with it; that is
untried.

The layers' symbols were plain text. Untried are chartta's own shapes, its
labels in inverse video, and what it costs to change them, such as the
phone's position each second.

The first way was chosen as it has been built, it keeps fast feedback, and
MapLibre draws the map and the symbols on it.

For chartta's plan:

- The first thing to try on the phone is a detailed area of chartta's
  OpenStreetMap, and a raster map, with chartta's symbols as layers. Whether
  MapLibre draws those fast enough is the main thing not known.
- An app says its version to `haskellApp` (`versionCode`, `versionName`), and
  its `sign` signs the release with the app's own key, which only that
  program reads. Before anyone else is given chartta, it needs a key. Until
  then it has the test key of this repository, as development builds always
  have. A check in `flake.nix` tries both; no phone has yet installed an app
  signed so.
- Threads that Haskell starts must end before ghcid's new code takes over,
  and what is to outlast that must be saved, as in SQLite.

### 8. The SDK builds other people's apps

The base is an SDK and an NDK directory (see Design). Small projects show
that each part works; real apps, pinned to a release and built for arm64
with our directories in place of Google's, show what is missing.

1. An app with Java and C, and no Haskell, builds: `.#c-app`. What the base
   gives is taken from packages in which all of Haskell's is an error, so
   that none of it can get in. To do: `bin/phone-check` with this app.
2. The base holds no APK builder and nothing that drives a phone: those are
   in `haskell/`, for who builds without Gradle. Done.
3. AntennaPod (Java) and Tusky (Kotlin) build with the SDK alone, and start
   on a phone. Done: `.#antennapod` and `.#tusky`, which `bin/apps-check`
   starts.
4. An app goes on the Play Store, which takes new apps as a bundle (.aab):
   Gradle makes one with our SDK, and the builder in `haskell/` makes one
   with `bundletool`. Each yields an APK that runs on a phone, and Play
   takes an upload of each. Both are made, and `bundletool` makes APKs of
   them: `.#bundled-app`, `.#bundled-gps-app`. That the Haskell one holds
   what the app's own APK does is the check `bundles`, and
   `bin/apps-check` saw both run. To do: the uploads.
5. aidl: an app with an `.aidl` file builds, then K-9 Mail, which is
   Thunderbird under its older name. They build: `.#aidl-app` and `.#k9`.
   `bin/phone-check` saw the first answer. To do: `bin/apps-check` with the
   second.
6. API 37, which K-9 Mail is compiled against from 24.0 on, as other apps
   will be: a second platform in the SDK directory. Done: `.#k9` is 26.1, and
   the check `sdk-37` does for 37 what `sdk` does for 36. The directory is
   `android-37.0`, as Gradle's plugin looks for a minor version from 37 on.
7. The base is checked alone, in seconds where it can be. Done:
   `bin/base-check`, and the checks `native`, `sdk` and `sdk-37`. After
   an edit to the SDK directory it takes 12 s, to what makes
   `android.jar` 40 s, and to bionic, which has the compiler's own
   libraries built anew, 90 s. C++ has the checks of milestone 9.

Demo: AntennaPod on a phone, built with nothing of Google's SDK.

### 9. An NDK directory

`.#android-ndk` is laid out as Google's r29 is: AOSP's build systems of that
release, clang 21 from nixpkgs, and headers, libraries and startup files made
from AOSP's source for API 21 to 36. It is for arm64 alone.

1. For C: a project with ndk-build, then Termux. Done: the check `ndk-build`,
   whose program runs in an emulator, and `.#termux`.
2. For C++ and all of Android's native API: a project with CMake, then
   Organic Maps. The checks `ndk-cmake`, which links with each of Android's
   libraries, and `ndk-headers` pass; `.#cpp-app` has Gradle do the same for an
   app.
3. As the C compiler and linker of other languages: Syncthing-Fork (Go),
   Mullvad VPN (Rust), then Joplin (React Native) and Immich (Flutter).
   The last two download engines already built, which are not ours to
   replace.

Many apps name an exact NDK version, so each has to be pointed at ours: in
Gradle, `ndkPath` is the directory and `ndkVersion` is "29.0.0".
Gradle's plugin takes `ANDROID_HOME`'s CMake alone unless `cmake.dir` in
`local.properties` says otherwise, or the project asks for a version "or later".

What Google's has and this has not: the other three architectures, the
sanitizers, libc and libz to link statically, OpenMP, clang-tidy and clangd,
`ndk-stack`, `ndk-gdb`, simpleperf, shaderc and googletest. An app that wants
one of them says which to add first.

Demo: Organic Maps on a phone.

### 10. Haskell on the two directories

1. Haskell's calls to Java are tested on an ordinary Java VM, in seconds and
   without a phone. Done: `bin/haskell-check`, and the check `haskell-layer`,
   which also have Java tell Haskell of activities, a service and new code.
   They take 2 s after an edit. A Java VM does not mind a thread that ends
   while Java still knows it, as Android does, so that is step 4's to show.
2. GHC takes its C compiler and libraries from the NDK directory. The least
   certain step: nixpkgs builds GHC with a C compiler that it wraps itself.
3. `haskellLibrary` makes a library for any app, Gradle's too: SimpleX
   Chat's builds.
4. What only Android can show, activities, services and callbacks, is one
   small app's to check on the phone.

Demo: an edit to the Haskell layer is checked without building the base.

### 11. Without Nix

1. The base's steps are scripts that take their sources, tools and output
   directory as arguments, and Nix calls them. What they are made from is one
   list, of repository, tag, hash and license.
2. The base builds in a Debian container by the distribution's own clang and
   JDK, and the apps of milestone 8 build with it.

Demo: AntennaPod, made with the base in a Debian container.
