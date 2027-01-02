# What the Android Gradle plugin looks for under ANDROID_HOME, with nothing
# of Google's SDK.
{
  lib,
  runCommand,
  writeText,
  writeShellScript,
  callPackage,
  jdk_headless,
  jdk25_headless,
  zip,
  aapt,
  android-tools,
  # One for each platform, oldest first.
  androidJars,
}:
let
  # Serves apps of every platform, as the build tools do.
  newest = lib.last androidJars;
  # Each version of the plugin asks for one of its own unless a project names
  # another. They are the same tools under each.
  buildToolsVersions = [
    "35.0.0"
    "36.0.0"
    "37.0.0"
  ];

  # How the plugin knows a package. It would write this file itself for a
  # package that lacks it, which it cannot in the Nix store.
  package =
    {
      path,
      name,
      # Of three numbers.
      version,
      details,
    }:
    writeText "package.xml" ''
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <common:repository
          xmlns:common="http://schemas.android.com/repository/android/common/02"
          xmlns:generic="http://schemas.android.com/repository/android/generic/02"
          xmlns:sdk="http://schemas.android.com/sdk/android/repo/repository2/03"
          xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
        <localPackage path="${path}" obsolete="false">
          ${details}
          <revision>
            <major>${lib.versions.major version}</major>
            <minor>${lib.versions.minor version}</minor>
            <micro>${lib.versions.patch version}</micro>
          </revision>
          <display-name>${name}, from readydroid</display-name>
        </localPackage>
      </common:repository>
    '';

  platform =
    { platform, release, ... }:
    package {
      path = "platforms;android-${platform}";
      name = "Android API ${platform}";
      version = "1.0.0";
      details = ''
        <type-details xsi:type="sdk:platformDetailsType">
              <api-level>${platform}</api-level>
              <extension-level>${release.extensionLevel}</extension-level>
              <base-extension>true</base-extension>
              <layoutlib api="15"/>
            </type-details>'';
    };
  buildTools =
    version:
    package {
      path = "build-tools;${version}";
      name = "Build tools";
      inherit version;
      details = ''<type-details xsi:type="generic:genericDetailsType"/>'';
    };
  # The plugin wants these too, if only to say that they are missing.
  platformTools = package {
    path = "platform-tools";
    name = "Platform tools";
    version = lib.versions.pad 3 android-tools.version;
    details = ''<type-details xsi:type="generic:genericDetailsType"/>'';
  };

  aidl = callPackage ./aidl.nix { };

  # The plugin takes the build tools for broken unless these are there, and
  # does without them: it has aapt2 from Maven, and aligns an APK itself. Those
  # for RenderScript, which Android has given up, only plugins up to 7 want.
  absent = [
    "aapt"
    "bcc_compat"
    "dexdump"
    "lld"
    "llvm-rs-cc"
    "split-select"
    "zipalign"
  ];
  absentTool = writeShellScript "absent-tool" ''
    echo "readydroid's Android SDK has no $(basename "$0") yet" >&2
    exit 1
  '';
in
runCommand "android-sdk"
  {
    nativeBuildInputs = [
      jdk_headless
      zip
    ];
    meta = {
      description = "The directory that Gradle builds Android apps with, without Google's SDK";
      inherit (newest.meta) homepage license;
    };
  }
  ''
    jar() {
      cp -r --no-preserve=mode "$3" "$1/NOTICES"
      find "$1" -exec touch -h -d 1980-01-01T00:00:00Z {} +
      (cd "$1" && find . -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$2")
    }

    ${lib.concatMapStrings (androidJar: ''
      platform=$out/platforms/android-${androidJar.platform}
      mkdir -p $platform
      cp ${platform androidJar} $platform/package.xml
      ln -s ${androidJar}/android.jar $platform
      ${lib.getExe' jdk25_headless "java"} ${./Parcelables.java} ${androidJar.stubs} > $platform/framework.aidl
      cp -r --no-preserve=mode ${androidJar.coreStubs} core
      # javac finds a package that the module java.base has nowhere else, so what
      # apps and libraries have classes of in the same package is not for it:
      # AndroidX's annotations, and Android's own.
      rm -r core/androidx core/android/annotation
      classes() { find . -name '*.class' | LC_ALL=C sort; }
      (cd core && classes) > core-classes
      sed 's#/[^/]*$##' core-classes | uniq | LC_ALL=C sort -u > core-packages
      (cd ${androidJar.stubs} && classes) | LC_ALL=C comm -13 core-classes - \
        | sed 's#/[^/]*$##' | LC_ALL=C sort -u | LC_ALL=C comm -12 - core-packages > split
      if [ -s split ]; then
        echo "apps would not find all of these packages:" >&2
        cat split >&2
        exit 1
      fi
      jar core $platform/core-for-system-modules.jar ${androidJar.notices}
      rm -r core
      cat > $platform/build.prop <<END
      ro.build.version.sdk=${androidJar.release.apiLevel}
      ro.build.version.codename=REL
      END
    '') androidJars}

    mkdir lambda
    javac -proc:none -nowarn -Xlint:-options -source 8 -target 8 -d lambda \
      -bootclasspath ${newest.coreStubs} \
      $(find ${newest.lambdaStubs} -name '*.java')
    jar lambda $PWD/core-lambda-stubs.jar ${newest.notices}
    ${lib.concatMapStrings (version: ''
      tools=$out/build-tools/${version}
      mkdir -p $tools
      cp ${buildTools version} $tools/package.xml
      echo Pkg.Revision=${version} > $tools/source.properties
      ln -s ${lib.getExe' aapt "aapt2"} ${lib.getExe aidl} $tools
      for tool in ${toString absent}; do
        install -m 755 ${absentTool} $tools/$tool
      done
      mkdir -p $tools/renderscript/{include,clang-include}
      cp core-lambda-stubs.jar $tools
    '') buildToolsVersions}
    mkdir $out/platform-tools
    cp ${platformTools} $out/platform-tools/package.xml
    echo Pkg.Revision=${lib.versions.pad 3 android-tools.version} > $out/platform-tools/source.properties
    ln -s ${android-tools}/bin/{adb,fastboot} $out/platform-tools
  ''
