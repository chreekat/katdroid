# The Android releases that there is an android.jar of, by what Gradle calls
# the platform: the API level, and from 37 on its minor version too.
let
  # Where the API is written down, in the repositories where both releases
  # have it in the same place. Which modules an app may use is
  # `combined_apis` in frameworks/base/api/Android.bp, less those that the
  # release's flags leave out.
  apiText = {
    "external/conscrypt" = [ "api/public" ];
    "external/icu" = [ "android_icu4j/api/public" ];
    "frameworks/base" = [
      "core/api"
      "libs/hwui/api"
      "location/api"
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
  # Those of a list by repository, with more.
  plus = list: more: list // builtins.mapAttrs (name: paths: (list.${name} or [ ]) ++ paths) more;
in
{
  "36" = {
    tag = "android-16.0.0_r2";
    apiLevel = "36";
    versionName = "16";
    extensionLevel = "17";
    apiText = plus apiText {
      "frameworks/base" = [
        "packages/CrashRecovery/framework/api"
        "packages/Vcn/framework-b/api"
      ];
    };
    inherit notices;
    overrides = [ ./overrides.txt ];
    # The release and those it takes its flags from, oldest first: `inherits`
    # in build/release/release_configs.
    flagsFrom = [
      "ap3a"
      "ap4a"
      "bp1a"
      "bp2a"
    ];
    hashes = {
      aconfig = "sha256-ybQtIMDfOzAblt296KJNN6lHTRR1T54xhGCPvVKaeeE=";
      apiText = "sha256-nuMPONeiHDzOolwVB3cshRIkaRpXwY8Z2arfyqcC1o4=";
      notices = "sha256-DeE+uJ3TBxFDoqK2gIOcFmTjxU6Yt5EGS5nfpN/QKLk=";
      lambdaStubs = "sha256-EXMxa+u8ODCGIODnBrBxOc6wdnFvQ5YAD1rCnTcm0j8=";
      annotations = "sha256-ZiZK4qHbPNl5lFKbqFkP075ZqqS3yha2XNlB7bAGlRA=";
      resources = "sha256-od9VaH/N0O/0+cjmjjTRYuCoZIIHXbQsqVnjSGQwYpE=";
    };
  };
  "37.0" = {
    tag = "android-17.0.0_r1";
    apiLevel = "37";
    versionName = "17";
    extensionLevel = "22";
    apiText = plus apiText {
      "external/conscrypt" = [ "api/nsc" ];
      "packages/modules/Connectivity" = [ "Vcn/framework-b/api" ];
      "packages/modules/CrashRecovery" = [ "framework/api" ];
      "packages/modules/NeuralNetworks" = [ "framework/api" ];
      "packages/modules/NpuManager" = [ "framework/api" ];
      "packages/modules/Profiling" = [ "anomaly-detector/framework/api" ];
      "packages/modules/Telephony" = [
        "framework/api"
        "telecom/framework/api"
      ];
      "packages/modules/UprobeStats" = [ "framework/api" ];
      "packages/modules/WebApp" = [ "framework/api" ];
    };
    notices = plus notices {
      "packages/modules/NeuralNetworks" = [ "LICENSE" ];
      "packages/modules/Virtualization" = [ "NOTICE" ];
    };
    overrides = [
      ./overrides.txt
      ./overrides-37.txt
    ];
    flagsFrom = [
      "ap3a"
      "ap4a"
      "bp1a"
      "bp2a"
      "bp3a"
      "bp4a"
      "mainline_2026_01"
      "mainline_2026_02"
      "cp1a"
      "mainline_2026_03"
      "mainline_2026_04"
      "cp2a"
    ];
    hashes = {
      aconfig = "sha256-Y78cfuIYjliyoHzBEhiSY8ruDIGHZVwq/0c74ZXiq1Q=";
      apiText = "sha256-ZJZbNZtvzhhlS8YeLPTXuoaNjD6NeJIxTN4fHNpbjSU=";
      notices = "sha256-DQUdpvqgyTJ3abr1NtgDb9wJage9Fcb/BF+1Qlxy5eQ=";
      lambdaStubs = "sha256-EXMxa+u8ODCGIODnBrBxOc6wdnFvQ5YAD1rCnTcm0j8=";
      annotations = "sha256-ZiZK4qHbPNl5lFKbqFkP075ZqqS3yha2XNlB7bAGlRA=";
      resources = "sha256-DhM5BYdLkh/2zW7Oda9BQtmEU47yqfEHrFJlsxeNrqQ=";
    };
  };
}
