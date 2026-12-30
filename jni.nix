# The directory with jni.h, which the NDK has in its sysroot. AOSP keeps it
# apart from bionic.
{ fetchzip }:
let
  libnativehelper = fetchzip {
    url = "https://android.googlesource.com/platform/libnativehelper/+archive/refs/tags/android-16.0.0_r4.tar.gz";
    hash = "sha256-QIkkTPpaj86Q18omQFZBWKvnMP8hNgxH3jmcX0yks9g=";
    stripRoot = false;
  };
in
"${libnativehelper}/include_jni"
