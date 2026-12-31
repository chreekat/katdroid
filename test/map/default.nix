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
    "jni.hpp" = {
      from = "mapbox/jni.hpp/57ca9ed4bbeb22ed8d20a55063dcaa217ba47f42/LICENSE.txt";
      hash = "sha256-ZA9itLbpQGRbltEkFubbhO0ZHrz9EMOgzMmhM48iJyY=";
    };
    "HarfBuzz" = {
      from = "harfbuzz/harfbuzz/c1eb66d4159fec311334aee5c0a59384491d3989/COPYING";
      hash = "sha256-uo+BDyRVwvCOLVa7SbcvN/z2jx9PreOJd8/XNyBQrWQ=";
    };
    "PMTiles" = {
      from = "protomaps/PMTiles/e232df55745642b39f0cc1edfc85df2633bce29c/LICENSE";
      hash = "sha256-A3HDjzOINff8E+1xF289khROIsi3NqMcztV62762R7M=";
    };
    "unordered_dense" = {
      from = "martinus/unordered_dense/729896c7ba8bbd9da5573679270133086d05b5dd/LICENSE";
      hash = "sha256-T1pic0iZ7AuoXT6CZKftH8tLy48LQ1nAr9YntjFK5Zk=";
    };
    "MapLibre-Tile" = {
      from = "maplibre/maplibre-tile-spec/751ebb1837e4fd03c9074b91fce24727013c1868/LICENSE-MIT";
      hash = "sha256-vT6msxBlWarfAbDLDhijQV9rRoi6yYc8MEL73uIGmlQ=";
    };
  };
  chartta =
    name: hash:
    fetchurl {
      url = "https://raw.githubusercontent.com/chreekat/chartta/0ba68adcc25928ec1b3996dded039fa71e3e5df8/app/test/map/${name}";
      inherit hash;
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
    ${lib.concatStrings (lib.mapAttrsToList (name: file: "cp ${file} $out/licenses/maplibre/${name}\n") licenses)}
    # A chartta map in small: the world at zooms 0 and 1.
    cp ${chartta "osm.pmtiles" "sha256-DyKzbNld8x06sve07Ucxntn0zpLTYhY+/zG99TQkZ8o="} $out/osm.pmtiles
    # Which says whose data it is.
    cp ${chartta "README.md" "sha256-CQdtjSd9Ey2fIuermv9n9BSSb9ZQYnI51nvkB8bVOaE="} $out/licenses/osm.pmtiles.md
    cp ${./land-cover.md} $out/licenses/osm.pmtiles-land-cover.md
    cp ${spdx-license-list-data.text}/text/{ODbL-1.0,CC-BY-4.0}.txt $out/licenses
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
