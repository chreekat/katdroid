# katdroid

A from-source, redistributable toolchain for building Android apps, GHC
included. See [PLAN.md](PLAN.md).

So far: a C compiler and GHC 9.10 that cross-compile from x86_64 Linux to
aarch64 Android, on a bionic built from AOSP's source. What they build runs
on a phone, from a shell and from inside an APK. And the `android.jar` that
an app is compiled against, for API level 36.

```sh
nix build .#ghc              # the GHC
nix build .#haskell-library  # a Haskell shared library built with it
nix build .#android-jar      # the API's classes and the platform's resources
nix build .#test-app         # an APK that calls the Haskell library
```
