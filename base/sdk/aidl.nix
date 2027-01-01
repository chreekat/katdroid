# The tool that turns .aidl files, the interfaces that apps offer each other,
# into Java, built from AOSP's source.
{
  lib,
  clangStdenv,
  fetchzip,
  bison,
  flex,
  fmt,
  gtest,
}:
let
  tag = "android-16.0.0_r2";
  aosp =
    repository: hash:
    fetchzip {
      url = "https://android.googlesource.com/platform/${repository}/+archive/refs/tags/${tag}.tar.gz";
      inherit hash;
      stripRoot = false;
    };
  libbase = aosp "system/libbase" "sha256-w72aw9t1+kj/sjFtMXA9l+xSgOn5OxY8qSywRZ0jeiI=";
  logging = aosp "system/logging" "sha256-R6cOwX3VLGx9x5rvU+7XVQCCVw/xcufg0HJz5Na1lUk=";
in
clangStdenv.mkDerivation {
  pname = "aidl";
  version = lib.removePrefix "android-" tag;
  src = aosp "system/tools/aidl" "sha256-1NTbYp/RAC6bCcOiw7LK33rLoNirjgw68EKc1MS06SE=";
  nativeBuildInputs = [
    bison
    flex
  ];
  buildInputs = [
    fmt
    gtest
  ];
  # What Android.bp there has it built from, and of the two libraries what it
  # comes to use.
  buildPhase = ''
    runHook preBuild
    bison --defines=aidl_language_y.h -o aidl_language_y.cpp aidl_language_y.yy
    flex -o aidl_language_l.cpp aidl_language_l.ll
    # Android's user ids, which the log's code only asks for on a phone.
    install -D /dev/null private/android_filesystem_config.h
    mkdir objects
    sources=$(ls *.cpp | grep -vE '_unittest\.cpp$')
    for source in $sources \
      ${libbase}/{file,logging,posix_strerror_r,stringprintf,strings,threads}.cpp \
      ${logging}/liblog/{logger_name,logger_write,properties}.cpp
    do
      echo "$source"
    done | xargs -P $NIX_BUILD_CORES -I{} sh -c '$CXX -std=gnu++20 -O1 -DPLATFORM_SDK_VERSION=36 \
      -DLIBLOG_LOG_TAG=1006 -DSNET_EVENT_LOG_TAG=1397638484 -DANDROID_DEBUGGABLE=0 \
      -I. -Iinclude -I${libbase}/include -I${logging}/liblog/include -c {} -o objects/$(echo {} | tr / _).o'
    $CXX objects/*.o -lfmt -lgtest -o aidl
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -D aidl $out/bin/aidl
    install -D -m 644 NOTICE $out/share/licenses/aidl/NOTICE
    runHook postInstall
  '';
  meta = {
    description = "Turns .aidl files into Java";
    homepage = "https://android.googlesource.com/platform/system/tools/aidl/";
    license = lib.licenses.asl20;
    mainProgram = "aidl";
  };
}
