# What android.jar is made from, of the Android release that is API level 36.
{
  lib,
  stdenvNoCC,
  fetchzip,
  curl,
  python3,
  runCommand,
}:
let
  tag = "android-16.0.0_r2";
  aosp = "https://android.googlesource.com/platform";

  # Where the API is written down. Which modules an app may use is
  # `combined_apis` in frameworks/base/api/Android.bp, less those that its
  # release flags leave out.
  apiText = {
    "external/conscrypt" = [ "api/public" ];
    "external/icu" = [ "android_icu4j/api/public" ];
    "frameworks/base" = [
      "core/api"
      "libs/hwui/api"
      "location/api"
      "packages/CrashRecovery/framework/api"
      "packages/Vcn/framework-b/api"
    ];
    "libcore" = [ "api" ];
    "packages/modules/AdServices" = [
      "adservices/framework/api"
      "sdksandbox/framework/api"
    ];
    "packages/modules/AppSearch" = [ "framework/api" ];
    "packages/modules/Bluetooth" = [ "framework/api" ];
    "packages/modules/ConfigInfrastructure" = [ "framework/api" ];
    "packages/modules/Connectivity" = [
      "Tethering/common/TetheringLib/api"
      "framework-t/api"
      "framework/api"
    ];
    "packages/modules/DeviceLock" = [ "framework/api" ];
    "packages/modules/HealthFitness" = [ "framework/api" ];
    "packages/modules/IPsec" = [ "api" ];
    "packages/modules/Media" = [ "apex/framework/api" ];
    "packages/modules/Nfc" = [ "framework/api" ];
    "packages/modules/OnDevicePersonalization" = [ "framework/api" ];
    "packages/modules/Permission" = [
      "framework-s/api"
      "framework/api"
    ];
    "packages/modules/Profiling" = [ "framework/api" ];
    "packages/modules/Scheduling" = [ "framework/api" ];
    "packages/modules/SdkExtensions" = [ "java/android/os/ext/api" ];
    "packages/modules/StatsD" = [ "framework/api" ];
    "packages/modules/Uwb" = [
      "framework/api"
      "ranging/framework/api"
    ];
    "packages/modules/Virtualization" = [ "libs/framework-virtualization/api" ];
    "packages/modules/Wifi" = [ "framework/api" ];
    "packages/providers/MediaProvider" = [
      "apex/framework/api"
      "pdf/framework-v/api"
      "pdf/framework/api"
      "photopicker/framework/api"
    ];
  };
  # The notices of the repositories above that have them, and of the
  # resources. The others say in their build files that they are under the
  # Apache License, whose text is Soong's.
  notices = {
    "build/soong" = [ "licenses/LICENSE" ];
    "external/conscrypt" = [
      "LICENSE"
      "NOTICE"
    ];
    "external/icu" = [ "LICENSE" ];
    "frameworks/base" = [
      "NOTICE"
      "core/res/NOTICE"
      "libs/hwui/NOTICE"
    ];
    "libcore" = [
      "LICENSE"
      "NOTICE"
      "ojluni/src/main/NOTICE"
    ];
    "packages/modules/AdServices" = [ "NOTICE" ];
    "packages/modules/AppSearch" = [ "NOTICE" ];
    "packages/modules/Bluetooth" = [ "NOTICE" ];
    "packages/modules/OnDevicePersonalization" = [ "LICENSE" ];
    "packages/modules/Uwb" = [ "NOTICE" ];
  };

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

  aconfig = directory "build/release" "aconfig" "sha256-ybQtIMDfOzAblt296KJNN6lHTRR1T54xhGCPvVKaeeE=";
  # Android 16, and those it takes its flags from, oldest first: `inherits`
  # in build/release/release_configs.
  releases = [
    "ap3a"
    "ap4a"
    "bp1a"
    "bp2a"
  ];
in
{
  apiText = files "android-api-text" "sha256-nuMPONeiHDzOolwVB3cshRIkaRpXwY8Z2arfyqcC1o4=" (
    lib.mapAttrs (_: map (path: "${path}/current.txt")) apiText
  );
  notices = files "android-notices" "sha256-DeE+uJ3TBxFDoqK2gIOcFmTjxU6Yt5EGS5nfpN/QKLk=" notices;

  # What javac refers to from the code it writes for lambdas and the like.
  # Android has none of it: D8 replaces such code. The first three are not in
  # the text of the API.
  lambdaStubs = files "android-lambda-stubs" "sha256-EXMxa+u8ODCGIODnBrBxOc6wdnFvQ5YAD1rCnTcm0j8=" {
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
    directory "tools/metalava" "stub-annotations/src/main/java"
      "sha256-ZiZK4qHbPNl5lFKbqFkP075ZqqS3yha2XNlB7bAGlRA=";

  # The platform's own app, which is nothing but resources.
  resources =
    directory "frameworks/base" "core/res"
      "sha256-od9VaH/N0O/0+cjmjjTRYuCoZIIHXbQsqVnjSGQwYpE=";

  # The names of the features that the release turned on.
  flags = runCommand "android-flags-${tag}" { nativeBuildInputs = [ python3 ]; } ''
    python3 -I ${./turned-on.py} ${aconfig} ${toString releases} > $out
  '';
}
