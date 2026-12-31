# An app that draws a map with MapLibre, an Android library with C++ in it
# that uses many others. All that it draws is in the APK.
{
  lib,
  fetchurl,
  runCommand,
  spdx-license-list-data,
  haskellApp,
}:
let
  license = fetchurl {
    url = "https://raw.githubusercontent.com/maplibre/maplibre-native/android-v13.9.0/LICENSE.md";
    hash = "sha256-VUz/i29tLndinoxuq3aYRKuGrcYQyi1gQBui4Nzjwik=";
  };
in
haskellApp {
  name = "katdroid-map";
  manifest = ./AndroidManifest.xml;
  java = ./java;
  haskell = ./haskell;
  appResources = ./resources;
  appAssets = runCommand "assets" { } ''
    cp -r --no-preserve=mode ${./assets} $out
    mkdir -p $out/licenses/maplibre
    cp ${license} $out/licenses/maplibre/LICENSE.md
    # Of AndroidX, Kotlin's libraries, OkHttp, Okio, Gson and Timber.
    cp ${spdx-license-list-data.text}/text/Apache-2.0.txt $out/licenses
  '';
  # What org.maplibre.gl:android-sdk-opengl:13.9.0 needs, itself included.
  androidLibraries = map (
    { url, hash }:
    fetchurl {
      # Maven Central turns some networks away; Google keeps a copy.
      urls = [
        url
        (builtins.replaceStrings
          [ "https://repo1.maven.org/" ]
          [ "https://maven-central.storage-download.googleapis.com/" ]
          url
        )
      ];
      inherit hash;
    }
  ) (lib.importJSON ./libraries.json);
}
