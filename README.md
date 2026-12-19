# katdroid

A from-source, redistributable toolchain for building Android apps, GHC
included. See [PLAN.md](PLAN.md).

So far: a C compiler and GHC 9.10 that cross-compile from x86_64 Linux to
aarch64 Android, on a bionic built from AOSP's source. What they build runs
on a phone, tried from a shell and not yet from an APK.

```sh
nix build .#ghc              # the GHC
nix build .#haskell-library  # a Haskell shared library built with it
```
