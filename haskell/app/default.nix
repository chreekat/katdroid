# An app whose Haskell is in a module App, with a value `handler`: see
# haskell/Application.hs. Its Java extends readydroid.HaskellActivity and, to go on
# without an activity, readydroid.HaskellService.
#
# The sources are the same for a release and for development. A development
# build has none of the app's Haskell in it, but GHC's interpreter, which
# ghcid gives the app's Haskell while the app runs. It installs beside the
# release, under a name that ends in .dev, and is no use without ghcid: until
# the first GHCi has connected, adb can have it run any code, and only adb.
{
  lib,
  buildPackages,
  callPackage,
  haskellPackages,
  # ../apk.nix, but for the arguments that differ from app to app.
  apk,
  name,
  # Holds AndroidManifest.xml.
  manifest,
  # The directories of the app's Java and Haskell.
  java,
  haskell,
  # Of Hackage, given haskellPackages.
  packages ? (_: [ ]),
  # For GHC, whichever way it gets the app's Haskell: language extensions, and
  # what else the sources take for granted. readydroid's own modules get them
  # too, and don't compile with some, such as Haskell2010, Safe,
  # NoImplicitPrelude, RebindableSyntax or -Wall -Werror: those go in a
  # module's LANGUAGE and OPTIONS_GHC.
  ghcFlags ? [ ],
  # From here on, see apk.nix.
  appResources ? null,
  appAssets ? null,
  androidLibraries ? [ ],
  versionCode ? 1,
  versionName ? "1",
}:
let
  library =
    arguments:
    callPackage ../haskell-library.nix (
      {
        name = "app";
        exports = [
          "JNI_OnLoad"
          "Java_readydroid_Haskell_run"
          "Java_readydroid_Haskell_event"
        ];
      }
      // arguments
    );

  # Laid out as ../../test/jni does.
  native =
    library:
    buildPackages.runCommand "${name}-native" { } ''
      mkdir -p $out/lib $out/assets
      ln -s ${library}/lib $out/lib/arm64-v8a
      ln -s ${library}/licenses $out/assets/licenses
      cp -r ${./java} $out/java
    '';

  # What apk.nix takes of an app.
  source =
    manifest:
    buildPackages.runCommand "${name}-source" { } ''
      mkdir $out
      cp ${manifest} $out/AndroidManifest.xml
      ln -s ${java}/ $out/java
    '';

  header = buildPackages.runCommand "header" { } "install -D ${./jni.h} $out/readydroid.h";

  # Given flags that say where the app's Haskell is.
  releaseLibrary =
    flags:
    library {
      sources = [
        ./release/Release.hs
        ./release/release.c
        ./compiled/Run.hs
        ./jni.c
      ];
      inherit packages;
      flags = flags ++ map lib.escapeShellArg ghcFlags ++ [
        "-i${./haskell}"
        "-optc-I${header}"
      ];
    };

  developmentLibrary = library {
    sources = [
      ./development/Host.hs
      ./development/host.c
      ./compiled/Run.hs
      ./jni.c
    ];
    packages = packages: [
      # Its own way to serve listens on a port, for one GHCi after another.
      (buildPackages.haskell.lib.compose.overrideCabal (_: {
        postPatch = ''
          substituteInPlace src/IServ/Remote/Interpreter.hs \
            --replace-fail "(startInterpreter'," "(hook, startInterpreter',"
        '';
      }) packages.iserv-proxy)
    ];
    flags = [
      "-i${./haskell}"
      "-optc-I${header}"
      # See the functions named __wrap in host.c.
      "-optl-Wl,--wrap=loadNativeObj"
      "-optl-Wl,--wrap=mmapForLinker"
      "-optl-Wl,--wrap=mmapAnonForLinker"
      "-optl-Wl,--wrap=munmapForLinker"
    ];
  };

  # GHC's loader cannot have marks in its pointers: see ../iserv-loader.c.
  developmentManifest = buildPackages.runCommand "AndroidManifest.xml" { } ''
    ${buildPackages.python3}/bin/python3 -I - ${manifest} > $out <<'PYTHON'
    import sys
    import xml.etree.ElementTree as tree

    android = "http://schemas.android.com/apk/res/android"
    tree.register_namespace("android", android)
    manifest = tree.parse(sys.argv[1]).getroot()
    manifest.find("application").set(f"{{{android}}}allowNativeHeapPointerTagging", "false")
    # The phone has each only once, and the release may have it.
    for provider in manifest.iter("provider"):
        key, package = f"{{{android}}}authorities", manifest.get("package")
        provider.set(key, ";".join(
            package + ".dev" + name[len(package):] if name.startswith(package) else name
            for name in provider.get(key).split(";")))
    print(tree.tostring(manifest, encoding="unicode"))
    PYTHON
  '';
in
rec {
  release = apk {
    inherit name;
    source = source manifest;
    native = native (releaseLibrary [ "-i${haskell}" ]);
    inherit appResources appAssets androidLibraries versionCode versionName;
  };

  # Signs it with a key of the app's own: see apk.nix.
  sign = release.withOwnKey;

  development = apk {
    name = "${name}-dev";
    source = source developmentManifest;
    native = native developmentLibrary;
    inherit appResources appAssets androidLibraries versionCode versionName;
    linkFlags = [
      "--debug-mode"
      "--rename-manifest-package $(sed -n 's/.*package=\"\\([^\"]*\\)\".*/\\1/p' ${manifest}).dev"
      # So that resources are found under the name the app now has.
      "--rename-resources-package $(sed -n 's/.*package=\"\\([^\"]*\\)\".*/\\1/p' ${manifest}).dev"
    ];
  };

  # Runs GHCi for whichever development build listens on this machine.
  ghci = callPackage ./development/ghci.nix { inherit packages ghcFlags; };

  # Puts the development build on the phone and keeps it up to date.
  ghcid = callPackage ./development/ghcid.nix { inherit name development ghci; };

  # Puts a compiled app on the phone, without Nix building it anew.
  quick = callPackage ./development/quick.nix {
    inherit name;
    inherit (releaseLibrary [ ]) compile;
    shell = apk {
      name = "${name}-shell";
      source = source manifest;
      inherit appResources appAssets androidLibraries versionCode versionName;
      # The libraries beside libapp.so are the same in both builds.
      native = buildPackages.runCommand "${name}-shell-native" { } ''
        cp -rL --no-preserve=mode ${native developmentLibrary} $out
        rm $out/lib/arm64-v8a/libapp.so
      '';
    };
  };

  # For checking how each is made.
  haskellLibraries = {
    release = releaseLibrary [ "-i${haskell}" ];
    development = developmentLibrary;
  };
}
