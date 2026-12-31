# An app that draws a map with MapLibre, an Android library with C++ in it
# that uses many others. All that it draws is in the APK.
{
  fetchurl,
  runCommand,
  spdx-license-list-data,
  haskellApp,
  # app/maplibre.nix
  maplibre,
}:
let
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
    mkdir -p $out/licenses
    cp -r --no-preserve=mode ${maplibre.licenses} $out/licenses/maplibre
    # A chartta map in small: the world at zooms 0 and 1.
    cp ${chartta "osm.pmtiles" "sha256-DyKzbNld8x06sve07Ucxntn0zpLTYhY+/zG99TQkZ8o="} $out/osm.pmtiles
    # Which says whose data it is.
    cp ${chartta "README.md" "sha256-CQdtjSd9Ey2fIuermv9n9BSSb9ZQYnI51nvkB8bVOaE="} $out/licenses/osm.pmtiles.md
    cp ${./land-cover.md} $out/licenses/osm.pmtiles-land-cover.md
    cp ${spdx-license-list-data.text}/text/{ODbL-1.0,CC-BY-4.0}.txt $out/licenses
  '';
  androidLibraries = maplibre.libraries;
}
