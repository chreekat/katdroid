# What clang links into programs for the phone, built from LLVM's source:
# compiler-rt's builtins, libunwind, and the C++ library, which has the names
# that Google's has, so that libraries built with either work together.
{
  lib,
  stdenvNoCC,
  llvmPackages_21,
  cmake,
  ninja,
  python3,
  # The directory with clang and the sysroot, which lacks what this makes.
  toolchain,
  triple,
  # Of a number: the oldest that programs may ask for.
  apiLevel,
}:
let
  cmakeFlags = [
    "-GNinja"
    "-DCMAKE_BUILD_TYPE=Release"
    # An app's own library can hold the static ones.
    "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
    # CMake's own support for Android wants a whole NDK.
    "-DCMAKE_SYSTEM_NAME=Linux"
    "-DANDROID=1"
    "-DCMAKE_C_COMPILER=${toolchain}/bin/clang"
    "-DCMAKE_CXX_COMPILER=${toolchain}/bin/clang++"
    "-DCMAKE_ASM_COMPILER=${toolchain}/bin/clang"
    "-DCMAKE_AR=${toolchain}/bin/llvm-ar"
    "-DCMAKE_NM=${toolchain}/bin/llvm-nm"
    "-DCMAKE_RANLIB=${toolchain}/bin/llvm-ranlib"
  ]
  ++ map (language: "-DCMAKE_${language}_COMPILER_TARGET=${triple}${toString apiLevel}") [
    "C"
    "CXX"
    "ASM"
  ]
  # A program does not link before all of this is there.
  ++ [ "-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY" ];

  builtinsFlags = [
    "-DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON"
    "-DCOMPILER_RT_OS_DIR=linux"
    "-DCOMPILER_RT_USE_BUILTINS_LIBRARY=ON"
  ];

  librariesFlags = [
    "-DLLVM_ENABLE_RUNTIMES=libunwind;libcxxabi;libcxx"
    "-DLLVM_INCLUDE_TESTS=OFF"
    "-DLIBUNWIND_ENABLE_SHARED=OFF"
    # Each library that has an unwinder of its own keeps it to itself.
    "-DLIBUNWIND_HIDE_SYMBOLS=ON"
    "-DLIBUNWIND_USE_COMPILER_RT=ON"
    "-DLIBCXXABI_ENABLE_SHARED=OFF"
    "-DLIBCXXABI_USE_COMPILER_RT=ON"
    "-DLIBCXXABI_USE_LLVM_UNWINDER=ON"
    "-DLIBCXX_ABI_NAMESPACE=__ndk1"
    "-DLIBCXX_CXX_ABI=libcxxabi"
    "-DLIBCXX_ENABLE_ABI_LINKER_SCRIPT=OFF"
    "-DLIBCXX_ENABLE_STATIC_ABI_LIBRARY=ON"
    "-DLIBCXX_INCLUDE_BENCHMARKS=OFF"
    "-DLIBCXX_SHARED_OUTPUT_NAME=c++_shared"
    "-DLIBCXX_STATICALLY_LINK_ABI_IN_SHARED_LIBRARY=ON"
    "-DLIBCXX_STATICALLY_LINK_ABI_IN_STATIC_LIBRARY=OFF"
    "-DLIBCXX_STATIC_OUTPUT_NAME=c++_static"
    "-DLIBCXX_USE_COMPILER_RT=ON"
    # Android looks for a library by the one name.
    "-DCMAKE_PLATFORM_NO_VERSIONED_SONAME=ON"
  ]
  # What the oldest bionic lacks, or has in its libc, which CMake cannot tell
  # without linking.
  ++ map (feature: "-D${feature}=OFF") [
    "LIBCXXABI_HAS_CXA_THREAD_ATEXIT_IMPL"
    "LIBCXXABI_HAS_PTHREAD_LIB"
    "LIBCXX_HAS_PTHREAD_LIB"
    "LIBCXX_HAS_RT_LIB"
    "LIBUNWIND_HAS_PTHREAD_LIB"
  ];
in
stdenvNoCC.mkDerivation {
  pname = "android-ndk-runtimes";
  inherit (llvmPackages_21.clang-unwrapped) version;

  unpackPhase = ''
    mkdir source
    (cd ${llvmPackages_21.llvm.monorepoSrc} && cp -r --no-preserve=mode --parents -t $OLDPWD/source \
      cmake compiler-rt libc libcxx libcxxabi libunwind llvm/{cmake,utils} runtimes third-party)
    cd source
  '';

  nativeBuildInputs = [
    cmake
    ninja
    python3
  ];
  dontConfigure = true;

  buildPhase = ''
    cmake -S compiler-rt/lib/builtins -B builtins ${lib.escapeShellArgs (cmakeFlags ++ builtinsFlags)}
    ninja -C builtins

    # The libraries are linked with the builtins, which clang takes from its
    # own directory.
    cp -r --no-preserve=mode $(${toolchain}/bin/clang -print-resource-dir) resources
    mkdir -p resources/lib/linux/aarch64
    cp $(find builtins -name 'libclang_rt.builtins-aarch64*.a') resources/lib/linux/libclang_rt.builtins-aarch64-android.a
    flags="-resource-dir=$PWD/resources"
    cmake -S runtimes -B libraries ${lib.escapeShellArgs (cmakeFlags ++ librariesFlags)} \
      -DCMAKE_INSTALL_PREFIX=$PWD/installed \
      -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" -DCMAKE_ASM_FLAGS="$flags"
    ninja -C libraries
    ninja -C libraries install
  '';

  installPhase = ''
    runtime=$out/lib/clang/21/lib/linux
    mkdir -p $runtime/aarch64 $out/sysroot/usr/{include,lib/${triple}} $out/NOTICES
    cp resources/lib/linux/libclang_rt.builtins-aarch64-android.a $runtime
    cp installed/lib/libunwind.a $runtime/aarch64
    # The builtins have what GCC keeps in a library of its own.
    echo 'INPUT(../libclang_rt.builtins-aarch64-android.a)' > $runtime/aarch64/libatomic.a
    cp installed/lib/libc++_shared.so installed/lib/libc++_static.a installed/lib/libc++abi.a \
      $out/sysroot/usr/lib/${triple}
    cp -r installed/include/. $out/sysroot/usr/include
    for part in compiler-rt libunwind libcxxabi libcxx; do
      cp $part/LICENSE.TXT $out/NOTICES/$part
    done
  '';
  # All of it is for the phone.
  dontFixup = true;

  meta = {
    description = "The C++ library and the compiler's own libraries, for Android";
    homepage = "https://llvm.org";
    license = [
      lib.licenses.asl20
      lib.licenses.llvm-exception
      lib.licenses.mit
      lib.licenses.ncsa
    ];
  };
}
