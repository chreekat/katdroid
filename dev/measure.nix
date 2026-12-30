# bin/phone-check's kind of run, for the time from an edit to the phone.
{
  buildPackages,
  haskellPackages,
  callPackage,
  dev-app,
  gps-app,
}:
let
  sources = buildPackages.runCommand "dev-app-sources" { } ''
    mkdir $out
    cp ${./app}/*.hs ${../test/gps/JNI.hs} $out
    mv $out/*-JNI.hs $out/JNI.hs
  '';
  large = buildPackages.runCommand "dev-large-sources" { } ''
    mkdir $out
    cp -r --no-preserve=mode ${haskellPackages.ghc.src}/libraries/Cabal/Cabal-syntax/src/* $out
    cp ${sources}/{Handler,JNI,Reload}.hs ${./large}/App.hs $out
    sed -i '1i {-# LANGUAGE GHC2021 #-}' $out/JNI.hs
    # A number in a module that much is built on and one in a module near the
    # top, for the edits.
    number() {
      sed -i "0,/^  (/s//  ( $2,/" $out/Distribution/$1
      printf '\n%s :: Int\n%s = 24\n{-# NOINLINE %s #-}\n' $2 $2 $2 >> $out/Distribution/$1
    }
    number Types/Version.hs versionV
    number PackageDescription/Parsec.hs versionP
  '';
in
buildPackages.writeShellApplication {
  name = "dev-measure";
  excludeShellChecks = [ "SC2154" ];
  runtimeInputs = [
    buildPackages.android-tools
    buildPackages.procps
    buildPackages.util-linux
  ];
  text = ''
    set +e
    ghcid=${callPackage ./ghcid.nix { }}/bin/dev-ghcid
    app=${dev-app}
    gps=${gps-app}
    sources=${sources}
    large=${large}
  ''
  + builtins.readFile ./measure.sh;
}
