# Other people's apps, built by Gradle with our SDK directory: for finding
# what it lacks. Each is a release, and is the source that F-Droid built it
# from.
{
  lib,
  stdenvNoCC,
  fetchurl,
  aapt,
  apksigner,
  gradle-packages,
  jdk21_headless,
  # What ANDROID_HOME points at.
  androidSdk,
}:
let
  # The Gradle that an app names: its Android plugin may not run on another.
  gradleOf =
    { version, hash }:
    (gradle-packages.mkGradle {
      inherit version hash;
      defaultJava = jdk21_headless;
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
      ];
      # Everything Gradle fetches. To write it anew:
      # $(nix build --print-out-paths .#NAME.mitmCache.updateScript)
      mitmCache = gradle.fetchDeps {
        pkg = finalAttrs.finalPackage;
        data = deps;
      };
      env.ANDROID_HOME = androidSdk;
      # The aapt2 that the plugin fetches is linked for other systems than Nix's.
      gradleFlags = [ "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}" ];
      postPatch = ''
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
        apksigner sign --ks ${../../haskell/test.keystore} --ks-pass pass:katdroid \
          --out $out $(find ${module}/build/outputs/apk -name '*.apk')
      '';
    });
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
  # Has .aidl files. Releases from 24.0 on are compiled against API 37.
  k9 = app {
    name = "k9";
    release = "com.fsck.k9_39045";
    hash = "sha256-CD9/vHUM6aZhkV2YmDg1UYmErAApZvlOn3pFHSS2JJY=";
    module = "app-k9mail";
    variant = "FossRelease";
    gradleVersion = {
      version = "9.6.1";
      hash = "sha256-nA9/ruswbLFOQnmj4ITKa1lolAiaBjjmigfJRaMsnhQ=";
    };
    deps = ./k9/deps.json;
  };
}
