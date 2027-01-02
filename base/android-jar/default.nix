# The jar an app is compiled against, built from AOSP's source: the classes
# of Android's API, empty, and the platform's resources. The phone brings the
# real ones.
{
  lib,
  callPackage,
  runCommand,
  zip,
  # Which platform it is: a name in ./releases.nix.
  platform,
}:
let
  release = (import ./releases.nix).${platform};
  sources = callPackage ./sources.nix { inherit release; };
  metalava = callPackage ./metalava.nix { };
  stubs = callPackage ./stubs.nix { inherit sources metalava; };
  # The part that a JDK has too, for compiling Java 9 or later: javac then
  # takes it as the module java.base.
  coreStubs = callPackage ./stubs.nix {
    inherit sources metalava;
    repositories = [
      "external/conscrypt/api/public"
      "external/icu"
      "libcore"
    ];
    extraClasses = map (name: "${lambdaStubs}/invoke/${name}.java") [
      "LambdaMetafactory"
      "SerializedLambda"
      "StringConcatFactory"
    ];
  };
  lambdaStubs = "${sources.lambdaStubs}/libcore/ojluni/src/lambda/java/java/lang";
  resources = callPackage ./resources.nix {
    inherit sources;
    inherit (release) apiLevel versionName;
  };
in
runCommand "android-jar-${platform}"
  {
    nativeBuildInputs = [ zip ];
    passthru = {
      inherit
        platform
        release
        stubs
        coreStubs
        resources
        lambdaStubs
        ;
      inherit (sources) notices;
    };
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
