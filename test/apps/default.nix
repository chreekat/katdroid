# Other people's apps, built by Gradle with our SDK and NDK directories: for
# finding what they lack. Each is a release, and is the source that F-Droid
# built it from.
{
  lib,
  stdenvNoCC,
  fetchurl,
  aapt,
  apksigner,
  gradle-packages,
  jdk11_headless,
  jdk21_headless,
  # What ANDROID_HOME points at, and Gradle's ndkPath.
  androidSdk,
  androidNdk,
}:
let
  # The Gradle that an app names: its Android plugin may not run on another.
  gradleOf =
    {
      version,
      hash,
      java ? jdk21_headless,
    }:
    (gradle-packages.mkGradle {
      inherit version hash;
      defaultJava = java;
    }).wrapped;

  app =
    {
      name,
      # F-Droid's name for the release: the app's id and its version code.
      release,
      hash,
      # The directory of the app within the project.
      module ? "app",
      # The variant of the app, as Gradle's tasks name it.
      variant,
      gradleVersion,
      deps,
      # For one with native code, what its build takes besides the NDK.
      native ? null,
      # What its source needs changed.
      patch ? "",
    }:
    let
      gradle = gradleOf gradleVersion;
    in
    stdenvNoCC.mkDerivation (finalAttrs: {
      name = "${name}.apk";
      src = fetchurl {
        urls = [
          "https://f-droid.org/repo/${release}_src.tar.gz"
          "https://f-droid.org/archive/${release}_src.tar.gz"
        ];
        inherit hash;
      };
      nativeBuildInputs = [
        gradle
        apksigner
      ]
      ++ lib.optionals (native != null) native;
      # Everything Gradle fetches. To write it anew:
      # $(nix build --print-out-paths .#NAME.mitmCache.updateScript)
      mitmCache = gradle.fetchDeps {
        pkg = finalAttrs.finalPackage;
        data = deps;
      };
      env.ANDROID_HOME = androidSdk;
      # The aapt2 that the plugin fetches is linked for other systems than Nix's.
      gradleFlags = [ "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}" ];
      postPatch =
        lib.optionalString (native != null) ''
          # What F-Droid's build found out about its own NDK.
          find . -name .cxx -prune -exec rm -r {} +
          # An app names the version of the NDK that it was written for.
          sed -i -E 's#^( *)ndkVersion[ =].*#\1ndkVersion = "${androidNdk.version}"\n\1ndkPath = "${androidNdk}"#' \
            $(find . -name '*.gradle' -o -name '*.gradle.kts')
        ''
        + patch
        + ''
          # Names the SDK of the machine F-Droid built on.
          rm -f local.properties
          # K-9 Mail asks for 10 GB, which is more than a CI machine may have.
          sed -i 's/-Xmx10g/-Xmx6g/g' gradle.properties
          # Each keeps one project's build from touching another's, as Nix's
          # additions to the build do.
          sed -i '/isolated-projects\|configuration-cache/d' gradle.properties
          # Google's copy of Maven Central, which has no limit on how much one
          # address fetches. Gradle's own repository sends on to the original for
          # what it lacks, and has a few files of its own, which an app may
          # have the checksums of.
          central='maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2"); '
          sed -i "s#mavenCentral()#$central }#
            s#gradlePluginPortal()#$central content { excludeModuleByRegex(\".*\", \".*[.]gradle[.]plugin\") } }; &#" \
            $(find . -name settings.gradle -o -name settings.gradle.kts)
          export ANDROID_USER_HOME=$TMPDIR/android
        '';
      gradleBuildTask = ":${module}:assemble${variant}";
      gradleUpdateTask = finalAttrs.gradleBuildTask;
      installPhase = ''
        apksigner sign --ks ${../test.keystore} --ks-pass pass:katdroid \
          --out $out $(find ${module}/build/outputs/apk -name '*.apk')
      '';
    });

  termuxPrograms = fetchurl {
    url = "https://github.com/termux/termux-packages/releases/download/bootstrap-2025.03.28-r1%2Bapt-android-7/bootstrap-aarch64.zip";
    sha256 = "c8d702b6f742935001c37cda81b8ac69504a95d5cf28f2899532dd8cd4b057eb";
  };
in
{
  antennapod = app {
    name = "antennapod";
    release = "de.danoeh.antennapod_3130095";
    hash = "sha256-Msi28o+ziQZeww3Fi41TX54KddP2CSp7eis/M2X24ZU=";
    variant = "FreeRelease";
    gradleVersion = {
      version = "9.3.1";
      hash = "sha256-smbV/2uQ6tptw7IMsJDjcxMC5VOifF0+TfHw12vq/wY=";
    };
    deps = ./antennapod/deps.json;
  };
  tusky = app {
    name = "tusky";
    release = "com.keylesspalace.tusky_145";
    hash = "sha256-C9eVPp0m4d6z1ERknP1GNbWWwrx1ygR2LJK1xXhAkAA=";
    variant = "BlueRelease";
    gradleVersion = {
      version = "9.0.0";
      hash = "sha256-j609eClspRgRPz0pAWYXx/k2fcAF+TK9nZO/RbpGBys=";
    };
    deps = ./tusky/deps.json;
  };
  # Has .aidl files, and is compiled against API 37.
  k9 = app {
    name = "k9";
    release = "com.fsck.k9_39049";
    hash = "sha256-gaYzyXaDm9qMsOm1fnBZq3iqwO6mRi8FyN4KElyiPHE=";
    module = "app-k9mail";
    variant = "FossRelease";
    gradleVersion = {
      version = "9.7.0";
      hash = "sha256-hPu6Rcf0xkq8d0YOHAD1Qen5YOPH7SU48e3hnqzYc64=";
    };
    deps = ./k9/deps.json;
  };
  # Has C, built with ndk-build.
  termux = app {
    name = "termux";
    release = "com.termux_1002";
    hash = "sha256-KmiSJEeWol4mwps6YDQtqBCCJCCFw9GZEYkg3TMcKcw=";
    variant = "Release";
    native = [ ];
    gradleVersion = {
      version = "7.2";
      hash = "sha256-9YFwmpw16cuS4W9YXSxLyZsrGl+F0rrb09xr/1nh5t0=";
      java = jdk11_headless;
    };
    deps = ./termux/deps.json;
    patch = ''
      # Termux is compiled against API 30, where our SDK begins with 36: that
      # takes a later plugin, an R8 that knows the platform's classes, and
      # doing without a method that the API has lost.
      sed -i 's/^compileSdkVersion=.*/compileSdkVersion=36/' gradle.properties
      sed -i 's/^android {/&\n    buildToolsVersion "35.0.0"/' */build.gradle
      sed -i "s#^ *classpath 'com.android.tools.build:gradle.*#classpath 'com.android.tools:r8:8.9.35'\nclasspath 'com.android.tools.build:gradle:7.1.3'#
        s#mavenCentral()#maven { url 'https://maven-central.storage-download.googleapis.com/maven2' }#" build.gradle
      sed -i '/setAppCacheEnabled/d' app/src/main/java/com/termux/app/activities/HelpActivity.java
      sed -i "s/'x86', 'x86_64', 'armeabi-v7a', 'arm64-v8a'/'arm64-v8a'/" */build.gradle
      # The programs that Termux starts with, which its build would fetch.
      sed -i -E '/downloadBootstrap\("(arm|i686|x86_64)"/d' app/build.gradle
      cp ${termuxPrograms} app/src/main/cpp/bootstrap-aarch64.zip
    '';
  };
}
