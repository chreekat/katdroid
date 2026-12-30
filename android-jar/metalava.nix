# Google's tool for Android's API files, from its Maven repository.
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  jre_headless,
}:
let
  # Written by bin/maven-lock.
  lock = lib.importJSON ./metalava.lock.json;
  repositories = {
    google = [ "https://dl.google.com/dl/android/maven2" ];
    central = [
      "https://repo1.maven.org/maven2"
      # Google's mirror, for when the above has had enough of an address.
      "https://maven-central.storage-download.googleapis.com/maven2"
    ];
  };
  jars = lib.concatLists (
    lib.mapAttrsToList (
      repository: urls:
      lib.mapAttrsToList (
        path: hash:
        fetchurl {
          urls = map (url: "${url}/${path}") urls;
          inherit hash;
        }
      ) lock.${repository}
    ) repositories
  );
in
stdenvNoCC.mkDerivation {
  pname = "metalava";
  inherit (lock) version;
  dontUnpack = true;
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    makeWrapper ${lib.getExe jre_headless} $out/bin/metalava \
      --add-flags "--add-opens=java.base/java.util=ALL-UNNAMED" \
      --add-flags "-cp ${lib.concatStringsSep ":" jars} com.android.tools.metalava.Driver"
  '';
  meta = {
    description = "Reads and writes descriptions of Android's API";
    homepage = "https://android.googlesource.com/platform/tools/metalava/";
    # The others are of libraries it comes with.
    license = [
      lib.licenses.asl20
      lib.licenses.bsd3
      lib.licenses.mit
    ];
    sourceProvenance = [ lib.sourceTypes.binaryBytecode ];
    mainProgram = "metalava";
  };
}
