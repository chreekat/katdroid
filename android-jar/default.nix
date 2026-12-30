# The jar an app is compiled against, built from AOSP's source: the classes
# of Android's API, empty, and the platform's resources. The phone brings the
# real ones.
{
  lib,
  callPackage,
  runCommand,
  zip,
}:
let
  sources = callPackage ./sources.nix { };
  stubs = callPackage ./stubs.nix {
    inherit sources;
    metalava = callPackage ./metalava.nix { };
  };
  resources = callPackage ./resources.nix {
    inherit sources;
    apiLevel = "36";
    versionName = "16";
  };
in
runCommand "android-jar-36"
  {
    nativeBuildInputs = [ zip ];
    passthru = { inherit stubs resources; };
    meta = {
      description = "What an Android app is compiled against";
      homepage = "https://source.android.com/";
      # Apache for most of it, the others for parts of libcore and ICU.
      license = [
        lib.licenses.asl20
        lib.licenses.gpl2Only
        lib.licenses.classpathException20
        lib.licenses.icu
      ];
    };
  }
  ''
    mkdir -p $out jar/NOTICES
    cp -r --no-preserve=mode ${stubs}/. jar
    cp -r --no-preserve=mode ${sources.notices}/. jar/NOTICES
    find jar -exec touch -d 1980-01-01T00:00:00Z {} +

    cp --no-preserve=mode ${resources} $out/android.jar
    cd jar
    find . -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ $out/android.jar
  ''
