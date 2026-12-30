# What the app has of Haskell, laid out as ../jni does.
{
  buildPackages,
  callPackage,
}:
let
  library = callPackage ../../haskell-library.nix {
    name = "gps";
    sources = [
      ./Gps.hs
      ./JNI.hs
      ./jni.c
    ];
    packages = packages: [
      packages.aeson
      packages.direct-sqlite
    ];
    exports = [
      "JNI_OnLoad"
      "Java_katdroid_gps_MainActivity_created"
    ];
  };
in
buildPackages.runCommand "katdroid-gps-native" { } ''
  mkdir -p $out/lib $out/assets $out/java
  ln -s ${library}/lib $out/lib/arm64-v8a
  ln -s ${library}/licenses $out/assets/licenses
''
