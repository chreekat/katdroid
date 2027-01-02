# Projects as they are for Google's NDK, built with our directory and run in
# an emulator with Android's real libc.
{
  lib,
  runCommand,
  cmake,
  ninja,
  qemu-user,
  androidNdk,
  androidRuntime,
}:
let
  sources = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../c/answer.c
      ../native/program.c
      ./c
      ./cpp
    ];
  };
  # Android's linker, given a program, runs it as if the phone had started it.
  run = "${lib.getExe' qemu-user "qemu-aarch64"} -E LD_LIBRARY_PATH=${androidRuntime}:$PWD/libraries ${androidRuntime}/linker64";

  # With the oldest API, where a thread's own variables are the compiler's to
  # emulate, and with the newest.
  levels = [
    "21"
    "36"
  ];
in
{
  ndk-build = runCommand "ndk-build" { } ''
    cp -r --no-preserve=mode ${sources} test
    ${lib.concatMapStrings (level: ''
      rm -rf test/ndk/c/{libs,obj}
      ${androidNdk}/ndk-build -C test/ndk/c APP_PLATFORM=android-${level} V=1
      built=$PWD/test/ndk/c/libs/arm64-v8a
      ${run} $built/program $built/libanswer-jni.so | tee output
      grep -q 'for API ${level}$' output
    '') levels}
    touch $out
  '';

  ndk-cmake =
    runCommand "ndk-cmake"
      {
        nativeBuildInputs = [
          cmake
          ninja
        ];
      }
      ''
        tools=${androidNdk}/toolchains/llvm/prebuilt/linux-x86_64
        # Level, C++ library, and CMake's other flags.
        build() {
          rm -rf build libraries
          mkdir libraries
          cmake -GNinja -S ${sources}/ndk/cpp -B build \
            -DCMAKE_TOOLCHAIN_FILE=${androidNdk}/build/cmake/android.toolchain.cmake \
            -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-$1 -DANDROID_STL=$2 "''${@:3}"
          ninja -C build -v program
          find $PWD/build $tools/sysroot/usr/lib/aarch64-linux-android -maxdepth 1 -name '*.so' -exec ln -s {} libraries \;
          TMPDIR=$PWD ${run} $PWD/build/program | tee output
          grep -q "for API $1$" output
        }
        for level in ${toString levels}; do
          build $level c++_shared -DBUILD_SHARED_LIBS=ON
          build $level c++_static
        done

        # By CMake's own support for Android, which finds the compiler itself.
        cmake -GNinja -S ${sources}/ndk/cpp -B own -DCMAKE_SYSTEM_NAME=Android -DCMAKE_SYSTEM_VERSION=29 \
          -DCMAKE_ANDROID_ARCH_ABI=arm64-v8a -DCMAKE_ANDROID_NDK=${androidNdk}
        ninja -C own

        # A library can hold all of the static C++ library.
        $tools/bin/aarch64-linux-android21-clang++ -nostdlib++ -shared -o whole.so \
          -Wl,--whole-archive -lc++_static -lc++abi -Wl,--no-whole-archive

        for file in own/program own/libandroid-api.so $tools/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so; do
          $tools/bin/llvm-readelf -lW $file | awk -v file=$file '
            $1 == "LOAD" { found = 1; if (strtonum($NF) % 16384) { print file ": " $0; bad = 1 } }
            END { exit bad || !found }'
        done
        touch $out
      '';

  # Each header can be included first, from C and from C++, as Soong requires
  # of those that Android gives.
  ndk-headers = runCommand "ndk-headers" { } ''
    tools=${androidNdk}/toolchains/llvm/prebuilt/linux-x86_64
    cd $tools/sysroot/usr/include
    find EGL GLES* KHR OMXAL SLES aaudio amidi android camera media unicode vulkan/vulkan.h jni.h zlib.h \
      -name '*.h' > $TMPDIR/headers
    wc -l < $TMPDIR/headers
    # Level, language and header.
    check() {
      case $3 in
        # These want others included before them, as Khronos means it.
        EGL/eglext*.h | GLES*/gl*ext.h) return ;;
        # Has C++ in it.
        EGL/Platform.h) if [ $2 = c ]; then return; fi ;;
        # Is stdlib.h's own.
        android/legacy_stdlib_inlines.h) return ;;
        # Calls what came with API 34.
        android/*_aidl.h) if [ $1 -lt 34 ]; then return; fi ;;
      esac
      echo "#include <$3>" | $tools/bin/clang --target=aarch64-linux-android$1 -x $2 -fsyntax-only - \
        || { echo "not for $2 with API $1: $3"; return 1; }
    }
    export -f check
    export tools
    for level in ${toString levels}; do
      for language in c c++; do
        xargs -P $NIX_BUILD_CORES -I {} bash -c "check $level $language {}" < $TMPDIR/headers
      done
    done
    touch $out
  '';
}
