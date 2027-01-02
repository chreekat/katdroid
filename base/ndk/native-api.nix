# Android's native API apart from bionic: what Soong's ndk_library and
# ndk_headers modules put in the NDK's sysroot, from the Android.bp files of
# the repositories that hold them.
{ fetchgit }:
let
  tag = "android-16.0.0_r4";
  aosp =
    {
      repository,
      hash,
      # Of the files to take, as in a .gitignore.
      files,
    }:
    fetchgit {
      url = "https://android.googlesource.com/platform/${repository}";
      rev = "refs/tags/${tag}";
      inherit hash;
      sparseCheckout = files;
      nonConeMode = true;
    };

  av = aosp {
    repository = "frameworks/av";
    hash = "sha256-fjmoGiEbKjByL56gjZ9gSY6NKGTRWPJd9kLkouesIfk=";
    files = [
      "/camera/ndk/include/camera/"
      "/camera/ndk/libcamera2ndk.map.txt"
      "/camera/ndk/NOTICE"
      "/media/libaaudio/include/aaudio/AAudio.h"
      "/media/libaaudio/include/aaudio/NOTICE"
      "/media/libaaudio/src/libaaudio.map.txt"
      "/media/ndk/include/media/"
      "/media/ndk/libmediandk.map.txt"
      "/media/ndk/NOTICE"
    ];
  };
  base = aosp {
    repository = "frameworks/base";
    hash = "sha256-Spqf024ZPIHt5X1BWkng9OKWtC0tUoAg8xW+kPukOak=";
    files = [
      "/NOTICE"
      "/media/native/midi/include/amidi/"
      "/media/native/midi/libamidi.map.txt"
      "/native/android/libandroid.map.txt"
      "/native/graphics/jni/libjnigraphics.map.txt"
    ];
  };
  icu = aosp {
    repository = "external/icu";
    hash = "sha256-L0V7rIaAH/w0mGdbMNdV+5UQWCGLuMABJrhjpBH2BTY=";
    files = [
      "/libicu/libicu.map.txt"
      "/libicu/ndk_headers/"
      "/LICENSE"
    ];
  };
  native = aosp {
    repository = "frameworks/native";
    hash = "sha256-bSp8RJx/1J4hGfC5tZOmJp5qhZM3C+hTu0ZP7FC7A5w=";
    files = [
      "/NOTICE"
      "/include/android/"
      "/libs/arect/NOTICE"
      "/libs/arect/include/android/"
      "/libs/binder/ndk/NOTICE"
      "/libs/binder/ndk/include_ndk/android/"
      "/libs/binder/ndk/libbinder_ndk.map.txt"
      "/libs/nativewindow/NOTICE"
      "/libs/nativewindow/include/android/"
      "/libs/nativewindow/libnativewindow.map.txt"
      "/opengl/include/EGL/"
      "/opengl/include/GLES*/"
      "/opengl/include/KHR/"
      "/opengl/libs/*.map.txt"
      "/vulkan/libvulkan/libvulkan.map.txt"
    ];
  };
  nativehelper = aosp {
    repository = "libnativehelper";
    hash = "sha256-/LROEz5ktpKZj1Ctv4VmxUEWzg32YxVUG5tfDgd7DQ4=";
    files = [
      "/NOTICE"
      "/include/android/"
      "/include_jni/jni.h"
      "/libnativehelper.map.txt"
    ];
  };
  neuralNetworks = aosp {
    repository = "packages/modules/NeuralNetworks";
    hash = "sha256-QkEDBydzOmZtQbicExzpodDa0cRj1bJj7q1zy/Yyo4I=";
    files = [
      "/runtime/NOTICE"
      "/runtime/include/NeuralNetworks.h"
      "/runtime/include/NeuralNetworksTypes.h"
      "/runtime/libneuralnetworks.map.txt"
    ];
  };
  sync = aosp {
    repository = "system/core";
    hash = "sha256-T4H3Qd3tnJRR9qWFQJmIl2qXEwAp+2evWH0HdH1jIBQ=";
    files = [
      "/libsync/NOTICE"
      "/libsync/include/ndk/sync.h"
      "/libsync/libsync.map.txt"
    ];
  };
  vulkan = aosp {
    repository = "external/vulkan-headers";
    hash = "sha256-kQ0Ci0kC3H/eiqgxEyAcR+Ipfbi1V88cRSl4UHSBg4E=";
    files = [
      "/include/"
      "/LICENSES/"
    ];
  };
  wilhelm = aosp {
    repository = "frameworks/wilhelm";
    hash = "sha256-zAz0zMAFysITq4SGkP60ov4yZ1KsdAPcYpMGk9ZODvc=";
    files = [
      "/include/OMXAL/"
      "/include/SLES/"
      "/src/*.map.txt"
    ];
  };
  zlib = aosp {
    repository = "external/zlib";
    hash = "sha256-gUh2Asw5WLYrwk1VNyhz+I2fTAWvbMOyhCJI5xS3Z/Y=";
    files = [
      "/LICENSE"
      "/libz.map.txt"
      "/zconf.h"
      "/zlib.h"
    ];
  };

  since = apiLevel: symbols: { inherit apiLevel symbols; };
in
{
  # Each library's symbol map, and the first API level that has the library.
  # Those that are older than what the NDK serves have 21.
  libraries = {
    libEGL = since 21 "${native}/opengl/libs/libEGL.map.txt";
    libGLESv1_CM = since 21 "${native}/opengl/libs/libGLESv1_CM.map.txt";
    libGLESv2 = since 21 "${native}/opengl/libs/libGLESv2.map.txt";
    libGLESv3 = since 21 "${native}/opengl/libs/libGLESv3.map.txt";
    libOpenMAXAL = since 21 "${wilhelm}/src/libOpenMAXAL.map.txt";
    libOpenSLES = since 21 "${wilhelm}/src/libOpenSLES.map.txt";
    libaaudio = since 26 "${av}/media/libaaudio/src/libaaudio.map.txt";
    libamidi = since 29 "${base}/media/native/midi/libamidi.map.txt";
    libandroid = since 21 "${base}/native/android/libandroid.map.txt";
    libbinder_ndk = since 29 "${native}/libs/binder/ndk/libbinder_ndk.map.txt";
    libcamera2ndk = since 24 "${av}/camera/ndk/libcamera2ndk.map.txt";
    libicu = since 31 "${icu}/libicu/libicu.map.txt";
    libjnigraphics = since 21 "${base}/native/graphics/jni/libjnigraphics.map.txt";
    libmediandk = since 21 "${av}/media/ndk/libmediandk.map.txt";
    libnativehelper = since 31 "${nativehelper}/libnativehelper.map.txt";
    libnativewindow = since 26 "${native}/libs/nativewindow/libnativewindow.map.txt";
    libneuralnetworks = since 27 "${neuralNetworks}/runtime/libneuralnetworks.map.txt";
    libsync = since 26 "${sync}/libsync/libsync.map.txt";
    libvulkan = since 24 "${native}/vulkan/libvulkan/libvulkan.map.txt";
    libz = since 21 "${zlib}/libz.map.txt";
  };

  # Files and directories of headers, by the directory that they go in.
  headers = {
    "." = [
      "${av}/media/libaaudio/include/aaudio"
      "${base}/media/native/midi/include/amidi"
      "${icu}/libicu/ndk_headers/uconfig_local.h"
      "${icu}/libicu/ndk_headers/unicode"
      "${native}/opengl/include/EGL"
      "${native}/opengl/include/GLES"
      "${native}/opengl/include/GLES2"
      "${native}/opengl/include/GLES3"
      "${native}/opengl/include/KHR"
      "${nativehelper}/include_jni/jni.h"
      "${vulkan}/include/vk_video"
      "${vulkan}/include/vulkan"
      "${wilhelm}/include/OMXAL"
      "${wilhelm}/include/SLES"
      "${zlib}/zconf.h"
      "${zlib}/zlib.h"
      "${av}/camera/ndk/include/camera"
      "${av}/media/ndk/include/media"
      "${native}/include/android"
      "${native}/libs/arect/include/android"
      "${native}/libs/binder/ndk/include_ndk/android"
      "${native}/libs/nativewindow/include/android"
      "${nativehelper}/include/android"
    ];
    android = [
      "${neuralNetworks}/runtime/include/NeuralNetworks.h"
      "${neuralNetworks}/runtime/include/NeuralNetworksTypes.h"
      "${sync}/libsync/include/ndk/sync.h"
    ];
  };

  # Each holds the licenses of what it has, as NOTICE or LICENSE.
  sources = {
    inherit
      av
      base
      icu
      native
      nativehelper
      neuralNetworks
      sync
      vulkan
      wilhelm
      zlib
      ;
  };
}
