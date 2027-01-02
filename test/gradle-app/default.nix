# An ordinary Android project, with Kotlin, Compose and a native library,
# built by Gradle with readydroid's SDK directory.
{
  lib,
  stdenvNoCC,
  aapt,
  gradle_9,
  jdk21_headless,
  spdx-license-list-data,
  # What ANDROID_HOME points at.
  androidSdk,
  # The Haskell library the app calls: ../jni.
  answer,
}:
let
  gradle = gradle_9.override { java = jdk21_headless; };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  name = "readydroid-compose.apk";
  # The second is what the Play Store takes of a new app.
  outputs = [
    "out"
    "bundle"
  ];
  src = ./.;
  nativeBuildInputs = [ gradle ];
  # Everything Gradle fetches. To write it anew:
  # $(nix build --print-out-paths .#gradle-app.mitmCache.updateScript)
  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./deps.json;
  };
  env.ANDROID_HOME = androidSdk;
  # The aapt2 that the plugin fetches is linked for other systems than Nix's.
  gradleFlags = [ "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}" ];
  postPatch = ''
    mkdir -p app/src/main/java
    cp -r --no-preserve=mode ${answer}/java/. app/src/main/java
    cp -r --no-preserve=mode ${answer}/lib app/src/main/jniLibs
    cp -r --no-preserve=mode ${answer}/assets app/src/main/assets
    # Of AndroidX, Compose and Kotlin's library.
    cp ${spdx-license-list-data.text}/text/Apache-2.0.txt app/src/main/assets/licenses
    cp ${../../haskell/test.keystore} test.keystore
    export ANDROID_USER_HOME=$TMPDIR/android
  '';
  gradleBuildTask = [
    ":app:assembleRelease"
    ":app:bundleRelease"
  ];
  gradleUpdateTask = finalAttrs.gradleBuildTask;
  installPhase = ''
    cp app/build/outputs/apk/release/app-release.apk $out
    cp app/build/outputs/bundle/release/app-release.aab $bundle
  '';
})
