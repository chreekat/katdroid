# Android's real libc and linker, for running programs for the phone in an
# emulator while building. Nothing links against them: apps use the phone's.
# AOSP publishes them built, under Apache and BSD licenses, for building its
# modules without the rest of Android.
{
  lib,
  runCommand,
  fetchurl,
  e2fsprogs,
  unzip,
}:
runCommand "android-runtime-16.0.0_r2"
  {
    apex = fetchurl {
      name = "com.android.runtime-arm64.apex";
      url = "https://android.googlesource.com/platform/prebuilts/runtime/+/refs/tags/android-16.0.0_r2/mainline/runtime/apex/com.android.runtime-arm64.apex?format=TEXT";
      hash = "sha256-g78NziSXKNrkgUm4DSi0gRXFStrZWjUhINWKasZp0fw=";
      # It comes in base64.
      downloadToTemp = true;
      postFetch = "base64 -d $downloadedFile > $out";
    };
    nativeBuildInputs = [
      e2fsprogs
      unzip
    ];
    meta = {
      description = "Android's libc and dynamic linker for aarch64";
      homepage = "https://android.googlesource.com/platform/prebuilts/runtime/";
      license = [
        lib.licenses.asl20
        lib.licenses.bsd3
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  }
  ''
    unzip -q $apex apex_payload.img assets/NOTICE.html.gz
    mkdir files $out
    debugfs -R 'rdump / files' apex_payload.img
    cp files/bin/linker64 files/lib64/bionic/lib{c,m,dl,dl_android}.so $out
    gunzip -c assets/NOTICE.html.gz > $out/NOTICE.html
  ''
