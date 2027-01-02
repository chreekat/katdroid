# readydroid

A from-source, redistributable toolchain for building Android apps, GHC
included. See [PLAN.md](PLAN.md).

So far: a C compiler and GHC 9.10 that cross-compile from x86_64 Linux to
aarch64 Android, on a bionic built from AOSP's source. What they build runs
on a phone, from a shell and from inside an APK. And, for API levels 36 and
37, the `android.jar` that an app is compiled against, and a directory to
point `ANDROID_HOME` at that Gradle builds an app with. Packages from Hackage
build too, Template Haskell included.

```sh
nix build .#ghc              # the GHC
nix build .#haskell-library  # a Haskell shared library built with it
nix build .#android-jar      # the API's classes and the platform's resources
nix build .#android-sdk      # the directory for ANDROID_HOME
nix build .#gps-app          # an APK written in Haskell, with SQLite and JNI
nix build .#map-app          # another, with MapLibre's map
nix build .#test-app         # an APK that calls the Haskell library
nix build .#gradle-app       # another, with Kotlin and Compose, by Gradle
```

To work on an app in Haskell, with a phone that adb reaches:

```sh
nix run .#gps-ghcid test/gps/haskell  # runs each saved edit in the app
nix run .#gps-quick test/gps/haskell  # compiles what changed and installs it
```

The first installs a development build beside the app, which runs what adb
hands it until ghcid has connected, and after that only what ghcid does.

`lib.x86_64-linux.haskellApp` makes both for an app of your own: see
[haskell/app/default.nix](haskell/app/default.nix), and [test/gps](test/gps) for an example.

Its `release` is signed with a test key that anyone has. Before you give the
app to someone, sign it with a key of your own, with `sign` of the same app
as a package of your flake:

```sh
nix run .#sign -- --ks ~/my-app.jks --out my-app.apk
```

Keep the key outside the flake's directory, which Nix can copy whole into its
store for all on the machine to read. `sign` asks for the password: given as
`--ks-pass pass:...` it would show in the list of processes and stay in the
shell's history.
