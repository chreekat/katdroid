# Other people's apps, built by Gradle with our SDK and NDK directories: for
# finding what they lack. Each is a release, and is the source that F-Droid
# built it from.
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  aapt,
  apksigner,
  buildGo127Module,
  callPackage,
  cmake,
  git,
  go_1_27,
  ninja,
  protobuf,
  python3,
  replaceVars,
  rustPlatform,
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
      flags ? [ ],
      # What its source needs changed.
      patch ? "",
      env ? { },
      cargoDeps ? null,
      # From the directory of the Gradle project.
      cargoRoot ? "..",
      # Where the app is built, from the directory of the Gradle project.
      built ? "${module}/build",
      # After Nix's changes to the source.
      preBuild ? null,
      # The directory of the Gradle project within the source.
      project ? ".",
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
      inherit cargoDeps preBuild;
      inherit cargoRoot;
      # Everything Gradle fetches. To write it anew:
      # $(nix build --print-out-paths .#NAME.mitmCache.updateScript)
      mitmCache = gradle.fetchDeps {
        pkg = finalAttrs.finalPackage;
        data = deps;
      };
      env = {
        ANDROID_HOME = androidSdk;
      }
      // lib.optionalAttrs (native != null) { ANDROID_NDK_HOME = androidNdk; }
      // env;
      # The aapt2 that the plugin fetches is linked for other systems than Nix's.
      gradleFlags = [
        "-Pandroid.aapt2FromMavenOverride=${lib.getExe' aapt "aapt2"}"
      ]
      ++ lib.optional (native != null) "-I${ndkScript}"
      ++ flags;
      # CMake is for Gradle to run.
      dontUseCmakeConfigure = true;
      dontUseNinjaBuild = true;
      postPatch =
        lib.optionalString (native != null) ''
          # What F-Droid's build found out about its own NDK.
          find . -name .cxx -prune -exec rm -r {} +
        ''
        + patch
        + ''
          cd ${project}
          # Names the SDK of the machine F-Droid built on.
          rm -f local.properties
          # K-9 Mail asks for 10 GB, and Mullvad VPN twice for 8, which is more
          # than a CI machine may have.
          sed -i 's/-Xmx10g/-Xmx6g/g; s/-Xmx8192M/-Xmx3g/g' gradle.properties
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
          --out $out $(find ${built}/outputs/apk -name '*.apk')
      '';
    });

  ndkScript = replaceVars ./ndk.init.gradle {
    ndkVersion = androidNdk.version;
    ndk = androidNdk;
  };

  # As files that Go fetches them from.
  syncthingModules =
    (buildGo127Module {
      name = "syncthing";
      inherit (apps.syncthing) src;
      modRoot = "syncthing/src/github.com/syncthing/syncthing";
      proxyVendor = true;
      vendorHash = "sha256-UWLgIKMglo6mVYlOYXXVoZwqoOQACvy+QnJqITBEZWA=";
    }).goModules;

  rustOf = callPackage ./rust.nix { };
  rust = rustOf {
    # What Mullvad VPN's rust-toolchain.toml names.
    version = "1.97.1";
    hash = "88f28fa9af20594179f85d6df67078dfd6fa93e2f6da5e1e9b0ac4997988ca4f";
    androidHash = "d664a49fb80d125d68f779112aa97d2a3f5def5f807a35540aa77fce0b350c4f";
  };

  termuxPrograms = fetchurl {
    url = "https://github.com/termux/termux-packages/releases/download/bootstrap-2025.03.28-r1%2Bapt-android-7/bootstrap-aarch64.zip";
    sha256 = "c8d702b6f742935001c37cda81b8ac69504a95d5cf28f2899532dd8cd4b057eb";
  };

  apps = {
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
    # Has C++, built with CMake, and uses OpenGL, Vulkan and much else of
    # Android's native API. Its data has its own licenses: see DATA_LICENSE.txt
    # in its source.
    organicmaps = app {
      name = "organicmaps";
      release = "app.organicmaps_26122602";
      hash = "sha256-y1y+s7Cvo9l+jOJwGC56wZHlsmxQ8P08HHWYaCJfjus=";
      project = "android";
      variant = "FdroidRelease";
      native = [
        cmake
        ninja
        python3
      ];
      flags = [ "-Parm64" ];
      gradleVersion = {
        version = "9.8.2";
        hash = "sha256-Ib1dot5JtkKQQHfzjA79x3eOkrPtCIk5LcphuX44lgc=";
      };
      deps = ./organicmaps/deps.json;
      patch = ''
        # The version comes from git, or from the day of the build without it.
        sed -i 's/( 0 $(date +%Y.%m.%d) )/( 2 2026.12.26 )/' tools/unix/version.sh
        # Looks at the APK with the aapt2 of Gradle's plugin.
        sed -i 's#aapt2Executable.get().absolutePath#"${lib.getExe' aapt "aapt2"}"#' android/groovy/permission-checker.gradle
      '';
    };
    # Has Go, whose compiler calls the NDK's for what is C and to link.
    syncthing = app {
      name = "syncthing";
      release = "com.github.catfriend1.syncthingfork_2020002";
      hash = "sha256-jMSInYkiWebPatPeGUkTHLMUIYkPcV1vCOQE6oP7LRY=";
      variant = "Release";
      native = [
        # For what runs here while it builds.
        stdenv.cc
        git
        go_1_27
        python3
      ];
      env.GOPROXY = "file://${syncthingModules}";
      gradleVersion = {
        version = "9.9.3";
        hash = "sha256-TyE1t0HycqzIjBaKUiAqCmP87uDNYe51PaeWlM0rHks=";
      };
      deps = ./syncthing/deps.json;
      patch = ''
        export HOME=$TMPDIR
        # It makes Go itself unless the one there is this.
        sed -i 's/^go_version = .*/go_version = "${go_1_27.version}"/' gradle/libs.versions.toml
        # What it would ask its git repository, which the source comes without.
        sed -i "s/^FORCE_DISPLAY_SYNCTHING_VERSION = .*/FORCE_DISPLAY_SYNCTHING_VERSION = 'v2.2.0'/
          s/^repository = .*/repository = 'f-droid'/
          s/^    'fetch',/    'version',/; s/^    '--tags'$//" syncthing/build-syncthing.py
        python3 - <<END
        import re
        path = "syncthing/build-syncthing.py"
        script = open(path).read()
        script = re.sub(r"    \{\n        'arch': '(arm|x86|x86_64)',.*?\n    \},?\n", "", script, flags=re.S)
        open(path, "w").write(script)
        END
        sed -i 's/isEnable = project.*/isEnable = false/' app/build.gradle.kts
        # Would ask GitHub about the licenses of what the app uses.
        echo 'aboutLibraries { offlineMode = true }' >> app/build.gradle.kts
        # settings.gradle.kts says where plugins are from.
        sed -i '/^buildscript {/,/^}/d' build.gradle.kts
      '';
    };
    # Has Rust, with C and assembly in what it uses.
    mullvad = app {
      name = "mullvad";
      release = "net.mullvad.mullvadvpn_26149000";
      hash = "sha256-E7zWGZtXA04Wa5FfvCHwyUdo6zBj03eC2bXk5duBLiQ=";
      project = "android";
      variant = "OssProdRelease";
      native = [
        protobuf
        python3
        rust
        rustPlatform.cargoSetupHook
        stdenv.cc
      ];
      cargoDeps = rustPlatform.fetchCargoVendor {
        name = "mullvad-crates";
        inherit (apps.mullvad) src;
        hash = "sha256-2z7LOsPqYI5+yjVK7PGoIKH3rqTqkKtdRMsf3pV2Kbs=";
      };
      env.CARGO_NET_OFFLINE = "true";
      flags = [
        "-Pmullvad.app.build.cargo.targets=arm64"
        # It would ask Rust for them, before the crates are to be had.
        "-Pmullvad.app.config.override.versionName=2026.14"
        "-Pmullvad.app.config.override.versionCode=26149000"
      ];
      gradleVersion = {
        version = "9.8.2";
        hash = "sha256-Ib1dot5JtkKQQHfzjA79x3eOkrPtCIk5LcphuX44lgc=";
      };
      deps = ./mullvad/deps.json;
      patch = ''
        patchShebangs building
        # The signatures of what Gradle fetches, which are fetched too. Nix has
        # the hashes.
        rm android/gradle/verification-*
        # F-Droid took members out of Cargo.toml that the lock file still has.
        sed -i '/"--locked"/d' android/app/build.gradle.kts
        # Would ask git whether the source is as it was.
        sed -i 's/if (!skipDirtyCheck.get()) .*//' android/gradle/build-logic/src/main/kotlin/utilities/Utils.kt
        # The protoc that the plugin fetches is linked for other systems than Nix's.
        sed -i 's#protoc { artifact = .* }#protoc { path = "${lib.getExe' protobuf "protoc"}" }#' \
          android/lib/user-preferences/build.gradle.kts
      '';
    };
  };
in
apps
