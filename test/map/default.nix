# An app that draws a map with MapLibre, an Android library with C++ in it
# that uses many others. All that it draws is in the APK.
{
  lib,
  fetchurl,
  runCommand,
  tippecanoe,
  spdx-license-list-data,
  haskellApp,
}:
let
  # Of what is in MapLibre's library, native code included. The first is for
  # all but those that follow, which MapLibre's own list leaves out.
  licenses = lib.mapAttrs (_: { from, hash }: fetchurl { url = "https://raw.githubusercontent.com/${from}"; inherit hash; }) {
    "LICENSE.md" = {
      from = "maplibre/maplibre-native/android-v13.9.0/platform/android/LICENSE.md";
      hash = "sha256-2zzEHix585Sh3d2JDFXCY0JhdQKaiY1RZ4IEmN3r8VI=";
    };
    "ICU" = {
      from = "maplibre/maplibre-native/android-v13.9.0/vendor/icu/LICENSE";
      hash = "sha256-TqwZRT3fNWR42zvmsQGm2HLQBGzcgiLfH/XJl91Ln74=";
    };
    "HarfBuzz" = {
      from = "harfbuzz/harfbuzz/10.1.0/COPYING";
      hash = "sha256-uo+BDyRVwvCOLVa7SbcvN/z2jx9PreOJd8/XNyBQrWQ=";
    };
    "PMTiles" = {
      from = "protomaps/PMTiles/fb83b768c4f5e42c1c4f083cbee7157a8ad4918a/LICENSE";
      hash = "sha256-A3HDjzOINff8E+1xF289khROIsi3NqMcztV62762R7M=";
    };
    "unordered_dense" = {
      from = "martinus/unordered_dense/v4.5.0/LICENSE";
      hash = "sha256-T1pic0iZ7AuoXT6CZKftH8tLy48LQ1nAr9YntjFK5Zk=";
    };
    "MapLibre-Tile" = {
      from = "maplibre/maplibre-tile-spec/ff9c5666bebf007d2c379b0f60afa585adaa88fe/LICENSE-MIT";
      hash = "sha256-vT6msxBlWarfAbDLDhijQV9rRoi6yYc8MEL73uIGmlQ=";
    };
  };
in
haskellApp {
  name = "katdroid-map";
  manifest = ./AndroidManifest.xml;
  java = ./java;
  haskell = ./haskell;
  appResources = ./resources;
  appAssets = runCommand "assets" { nativeBuildInputs = [ tippecanoe ]; } ''
    cp -r --no-preserve=mode ${./assets} $out
    mkdir -p $out/licenses/maplibre
    ${lib.concatStrings (lib.mapAttrsToList (name: file: "cp ${file} $out/licenses/maplibre/${name}\n") licenses)}
    # As chartta's maps are: vector tiles in one archive.
    tippecanoe --quiet -o $out/land.pmtiles -Z0 -z9 -l land ${./land.json}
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
