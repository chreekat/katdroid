# A project with C++, which Gradle has CMake build with the NDK directory.
{
  lib,
  stdenvNoCC,
  aapt,
  cmake,
  gradle_9,
  jdk21_headless,
  ninja,
  # What ANDROID_HOME and ANDROID_NDK_HOME point at.
  androidSdk,
  androidNdk,
}:
let
  gradle = gradle_9.override { java = jdk21_headless; };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  name = "readydroid-cpp.apk";
  src = ./.;
  nativeBuildInputs = [
    cmake
    gradle
    ninja
  ];
  # Only Gradle is to run it.
  dontUseCmakeConfigure = true;
  # Everything Gradle fetches. To write it anew:
  # $(nix build --print-out-paths .#cpp-app.mitmCache.updateScript)
  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./deps.json;
  };
  env = {
    ANDROID_HOME = androidSdk;
    ANDROID_NDK_HOME = androidNdk;
  };
  # The aapt2 that the plugin fetches is linked for other systems than Nix's.
  gradleFlags = [ "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}" ];
  postPatch = ''
    cp ${../test.keystore} test.keystore
    export ANDROID_USER_HOME=$TMPDIR/android
  '';
  gradleBuildTask = "assembleRelease";
  gradleUpdateTask = finalAttrs.gradleBuildTask;
  installPhase = ''
    cp build/outputs/apk/release/*-release.apk $out
  '';
})
