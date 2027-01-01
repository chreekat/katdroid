# Repairs nixpkgs' GHC and Hackage packages for Android, on top of
# ../base/overlay.nix.
final: prev:
let
  lib = prev.lib;
  target = prev.stdenv.targetPlatform;
in
lib.optionalAttrs (target.isAndroid && !target.useAndroidPrebuilt) {
  haskell = prev.haskell // {
    compiler = lib.mapAttrs (
      _: ghc:
      if !lib.isDerivation ghc then
        ghc
      else
        ghc.overrideAttrs (old: {
          # Android runs no program that is not position-independent. GHC would
          # tell clang not to make them so, if it could.
          postInstall = old.postInstall + ''
            ghc-settings-edit "$settingsFile" "C compiler supports -no-pie" NO
          '';
        })
    ) prev.haskell.compiler;
  };
}
// lib.optionalAttrs prev.stdenv.hostPlatform.isAndroid {
  haskell = prev.haskell // {
    packageOverrides = lib.composeExtensions prev.haskell.packageOverrides (
      self: super: {
        # Packages are for linking into the one library that an app loads. As
        # shared libraries they would also name the directory they were built
        # in.
        mkDerivation = package: super.mkDerivation ({ enableSharedLibraries = false; } // package);

        # What runs Template Haskell's splices, in an emulator while
        # building. It needs the real libc, which it finds before the one it
        # was linked against, as it does the linker.
        iserv-proxy = final.haskell.lib.compose.overrideCabal (old: {
          configureFlags = (old.configureFlags or [ ]) ++ [
            "--ghc-option=-optl-Wl,--dynamic-linker=${final.android-runtime}/linker64"
            "--ghc-option=-optl-Wl,-rpath,${final.android-runtime}"
          ];
          prePatch = (old.prePatch or "") + ''
            cp ${./iserv-loader.c} cbits/loader.c
            substituteInPlace iserv-proxy.cabal --replace-fail \
              "c-sources: cbits/symbols.aarch64-android.c" \
              "c-sources: cbits/symbols.aarch64-android.c, cbits/loader.c"
          '';
        }) super.iserv-proxy;
      }
    );
  };
}
