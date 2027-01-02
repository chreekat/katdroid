# What android.jar is made from, of one Android release.
{
  lib,
  stdenvNoCC,
  fetchzip,
  curl,
  python3,
  runCommand,
  # One of ./releases.nix.
  release,
}:
let
  inherit (release) tag hashes;
  aosp = "https://android.googlesource.com/platform";

  # Single files, in one download, as whole repositories take gigabytes.
  files =
    name: hash: paths:
    stdenvNoCC.mkDerivation {
      name = "${name}-${tag}";
      nativeBuildInputs = [ curl ];
      impureEnvVars = lib.fetchers.proxyImpureEnvVars;
      outputHashMode = "recursive";
      outputHash = hash;
      # Repository and path, with a colon between.
      files = lib.concatLists (
        lib.mapAttrsToList (repository: map (path: "${repository}:${path}")) paths
      );
      buildCommand = ''
        for file in $files; do
          repository=''${file%%:*} path=''${file#*:}
          mkdir -p "$(dirname "$out/$repository/$path")"
          # Gitiles gives a file's text only in base64. The hash above vouches
          # for the text, so the server needs no certificate, as in fetchurl.
          curl --insecure --fail --silent --show-error --location --retry 5 \
            "${aosp}/$repository/+/refs/tags/${tag}/$path?format=TEXT" \
            | base64 -d > "$out/$repository/$path"
        done
      '';
    };
  directory =
    repository: path: hash:
    fetchzip {
      url = "${aosp}/${repository}/+archive/refs/tags/${tag}/${path}.tar.gz";
      inherit hash;
      stripRoot = false;
    };

  aconfig = directory "build/release" "aconfig" hashes.aconfig;
in
{
  apiText = files "android-api-text" hashes.apiText (
    lib.mapAttrs (_: map (path: "${path}/current.txt")) release.apiText
  );
  notices = files "android-notices" hashes.notices release.notices;

  # What javac refers to from the code it writes for lambdas and the like.
  # Android has none of it: D8 replaces such code. The first three are not in
  # the text of the API.
  lambdaStubs = files "android-lambda-stubs" hashes.lambdaStubs {
    libcore = map (name: "ojluni/src/lambda/java/java/lang/${name}.java") [
      "invoke/LambdaMetafactory"
      "invoke/SerializedLambda"
      "invoke/StringConcatFactory"
      "invoke/CallSite"
      "invoke/LambdaConversionException"
      "invoke/MethodHandle"
      "invoke/MethodHandles"
      "invoke/MethodType"
      "invoke/StringConcatException"
      "runtime/SwitchBootstraps"
    ];
  };

  # The annotations that metalava's stubs carry.
  annotations =
    directory "tools/metalava" "stub-annotations/src/main/java" hashes.annotations;

  # The platform's own app, which is nothing but resources.
  resources =
    directory "frameworks/base" "core/res" hashes.resources;

  # Methods to add to the text of the API.
  inherit (release) overrides;

  # The names of the features that the release turned on.
  flags = runCommand "android-flags-${tag}" { nativeBuildInputs = [ python3 ]; } ''
    python3 -I ${./turned-on.py} ${aconfig} ${toString release.flagsFrom} > $out
  '';
}
