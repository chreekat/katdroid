# A Java project with .aidl files, which Gradle has the SDK's aidl turn into
# Java: its activity asks a service in another process.
{
  lib,
  stdenvNoCC,
  aapt,
  gradle_9,
  jdk21_headless,
  # What ANDROID_HOME points at.
  androidSdk,
}:
let
  gradle = gradle_9.override { java = jdk21_headless; };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  name = "katdroid-aidl.apk";
  src = ./.;
  nativeBuildInputs = [ gradle ];
  # Everything Gradle fetches. To write it anew:
  # $(nix build --print-out-paths .#aidl-app.mitmCache.updateScript)
  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./deps.json;
  };
  env.ANDROID_HOME = androidSdk;
  # The aapt2 that the plugin fetches is linked for other systems than Nix's.
  gradleFlags = [ "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}" ];
  postPatch = ''
    cp ${../../haskell/test.keystore} test.keystore
    export ANDROID_USER_HOME=$TMPDIR/android
  '';
  gradleBuildTask = "assembleRelease";
  gradleUpdateTask = finalAttrs.gradleBuildTask;
  installPhase = ''
    cp build/outputs/apk/release/*-release.apk $out
  '';
})
