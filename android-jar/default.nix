# The jar an app is compiled against, built from AOSP's own description of
# the API: a class for each public one of the platform, whose methods only
# throw. The phone brings the real ones.
{
  lib,
  stdenvNoCC,
  fetchzip,
  curl,
  python3,
  jdk_headless,
  zip,
  metalava,
}:
let
  # The release that is API level 36.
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
  signatures = lib.concatLists (
    lib.mapAttrsToList (
      repository: map (directory: "${repository}/+/refs/tags/${tag}/${directory}/current.txt")
    ) apiText
  );

  # One download for all of it, as whole repositories take gigabytes.
  api = stdenvNoCC.mkDerivation {
    name = "android-api-text-${tag}";
    nativeBuildInputs = [ curl ];
    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    outputHashMode = "recursive";
    outputHash = "sha256-jWJlLSK5R2qTIqOWVy4HEdr6TJAy9TMczEdMkkl6U/8=";
    inherit signatures;
    buildCommand = ''
      mkdir $out
      for signature in $signatures; do
        # Gitiles gives a file's text only in base64. The hash above vouches
        # for the text, so the server needs no certificate, as in fetchurl.
        curl --insecure --fail --silent --show-error --location --retry 5 \
          "${aosp}/$signature?format=TEXT" | base64 -d > $out/''${signature//[\/+]/_}
      done
    '';
  };

  # Which API flags each release turned on.
  aconfig = fetchzip {
    url = "${aosp}/build/release/+archive/refs/tags/${tag}/aconfig.tar.gz";
    hash = "sha256-ybQtIMDfOzAblt296KJNN6lHTRR1T54xhGCPvVKaeeE=";
    stripRoot = false;
  };
  # Android 16, and those it takes its flags from, oldest first: `inherits`
  # in build/release/release_configs.
  releases = [
    "ap2a"
    "ap3a"
    "ap4a"
    "bp1a"
    "bp2a"
  ];

  # The annotations that metalava's stubs carry.
  annotations = fetchzip {
    url = "${aosp}/tools/metalava/+archive/refs/tags/${tag}/stub-annotations/src/main/java.tar.gz";
    hash = "sha256-ZiZK4qHbPNl5lFKbqFkP075ZqqS3yha2XNlB7bAGlRA=";
    stripRoot = false;
  };
in
stdenvNoCC.mkDerivation {
  pname = "android-stubs";
  version = "36";

  dontUnpack = true;
  nativeBuildInputs = [
    python3
    jdk_headless
    metalava
    zip
  ];

  # The options are those that Soong runs metalava with to the same end, in
  # metalavaStubCmd of build/soong/java/java.go. Without a bootclasspath
  # there is no java.lang but the one in the stubs.
  buildPhase = ''
    runHook preBuild

    mkdir api annotations classes
    python3 -I ${./released-api.py} ${aconfig} ${lib.concatStringsSep "," releases} api ${api}/*
    metalava --quiet --source-files api/* --stubs stubs \
      --include-annotations \
      --force-convert-to-warning-nullability-annotations '+*:-android.*:+android.icu.*:-dalvik.*' \
      --hide UnresolvedImport --hide InvalidNullabilityOverride --hide ChangedDefault

    for name in android/annotation/{NonNull,Nullable} androidx/annotation/Recently{NonNull,Nullable}; do
      install -D -m 644 ${annotations}/$name.java annotations/$name.java
    done
    compile() {
      javac -proc:none -nowarn -Xlint:-options -source 8 -target 8 -d classes "$@"
    }
    find stubs annotations -name '*.java' > sources
    compile -bootclasspath "" @sources
    # Not for apps to use: AndroidX has annotations for them.
    find annotations -name '*.java' -exec sed -i 's/^public @interface/@interface/' {} +
    compile -bootclasspath classes $(find annotations -name '*.java')

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    find classes -exec touch -h -d @315532800 {} +
    (cd classes && find . -name '*.class' | LC_ALL=C sort | TZ=UTC zip -q -X -@ $out/android.jar)
    runHook postInstall
  '';

  passthru = { inherit api aconfig; };

  meta = {
    description = "Stub classes of Android's public API";
    homepage = "https://source.android.com/";
    # What the text of the API is under: Apache for most of it, the others
    # for parts of libcore and ICU.
    license = [
      lib.licenses.asl20
      lib.licenses.gpl2Only
      lib.licenses.classpathException20
      lib.licenses.icu
    ];
  };
}
