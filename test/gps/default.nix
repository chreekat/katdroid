# An app that does all in Haskell: it shows where the phone is and keeps that
# in SQLite.
{ haskellApp }:
haskellApp {
  name = "readydroid-gps";
  manifest = ./AndroidManifest.xml;
  java = ./java;
  haskell = ./haskell;
  appResources = ./resources;
  packages = packages: [
    packages.aeson
    packages.direct-sqlite
  ];
}
