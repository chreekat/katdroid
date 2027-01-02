# Bionic as a compiler needs it, built from AOSP's source: the headers, the
# startup objects, and libraries to link against. The libraries hold no
# code, only the names each one has at the given API level; the phone brings
# the real ones.
{
  lib,
  stdenvNoCC,
  fetchzip,
  python3,
  # A clang for Android that needs no libc.
  clang,
  # The Android API level to link against.
  apiLevel,
}:
let
  tag = "android-16.0.0_r4";
  aosp =
    { repository, hash }:
    fetchzip {
      url = "https://android.googlesource.com/platform/${repository}/+archive/refs/tags/${tag}.tar.gz";
      inherit hash;
      stripRoot = false;
    };

  bionic = aosp {
    repository = "bionic";
    hash = "sha256-hHcOC1GrqNOx3wgYhAVOgLTZrKl/XQ/G7uD1h6L155k=";
  };
  # For liblog: its symbols and android/log.h.
  logging = aosp {
    repository = "system/logging";
    hash = "sha256-mBoaqr+xgLcHgliWEvjsPG8UEN0CgSOH+KTYKK0iH3g=";
  };
  # For ndkstubgen, which writes a stub library's source from a symbol map.
  soong = aosp {
    repository = "build/soong";
    hash = "sha256-JS9HlQkpIQHfBjN3cfZRVTD+KSLVjvNPCfGvds32yxU=";
  };

  libraries = {
    libc = "${bionic}/libc/libc.map.txt";
    libm = "${bionic}/libm/libm.map.txt";
    libdl = "${bionic}/libdl/libdl.map.txt";
    liblog = "${logging}/liblog/liblog.map.txt";
  };

  prefix = clang.targetPrefix;

  # A library to link against for each symbol map, in the directory out.
  stubs =
    {
      libraries,
      apiLevel,
      out,
      clang,
    }:
    lib.concatStrings (
      lib.mapAttrsToList (name: symbols: ''
        PYTHONPATH=${soong}/cc python3 -c 'import ndkstubgen; ndkstubgen.main()' \
          --arch arm64 --api ${apiLevel} --api-map api-levels.json \
          ${symbols} ${name}.c ${name}.map ${name}.symbols
        ${clang} -shared -nostdlib -fno-builtin \
          -Wno-incompatible-library-redeclaration -Wno-builtin-requires-header -Wno-invalid-noreturn \
          -Wl,--version-script=${name}.map -Wl,-soname,${name}.so \
          -o ${out}/${name}.so ${name}.c
      '') libraries
    );

  # The cc_object modules under "crt" in bionic/libc/Android.bp, in the
  # directory out.
  startupObjects =
    {
      apiLevel,
      out,
      headers,
      clang,
      ld,
    }:
    let
      source = "${bionic}/libc/arch-common/bionic";
      compile = "${clang} -c -O2 -fPIC -isystem ${headers} -I${bionic}/libc/bionic -I${bionic}/libc/private -I${bionic}/libc -Wno-gcc-compat -Wall -Werror";
    in
    ''
      ${compile} -DPLATFORM_SDK_VERSION=${apiLevel} ${source}/crtbrand.S -o crtbrand.o
      ${compile} ${source}/crtbegin.c -o crtbegin.o
      ${compile} -DCRTBEGIN_STATIC ${source}/crtbegin.c -o crtbegin_static.o
      ${compile} ${source}/crtbegin_so.c -o crtbegin_so.o
      ${ld} -r -o ${out}/crtbegin_dynamic.o crtbegin.o crtbrand.o
      ${ld} -r -o ${out}/crtbegin_static.o crtbegin_static.o crtbrand.o
      ${ld} -r -o ${out}/crtbegin_so.o crtbegin_so.o crtbrand.o
      ${compile} ${source}/crtend.S -o ${out}/crtend_android.o
      ${compile} ${source}/crtend_so.S -o ${out}/crtend_so.o
      ${compile} ${source}/crt_pad_segment.S -o ${out}/crt_pad_segment.o
    '';

  # Where this derivation puts its own.
  ours = {
    inherit apiLevel;
    out = "$out/lib";
    clang = "${prefix}clang";
  };
in
stdenvNoCC.mkDerivation {
  pname = "bionic";
  version = tag;

  outputs = [
    "out"
    "dev"
  ];

  dontUnpack = true;
  nativeBuildInputs = [
    python3
    clang
  ];

  # What Soong's ndk_headers modules in bionic/libc/Android.bp put in the
  # NDK's sysroot, for the one architecture.
  installHeaders = ''
    mkdir -p $dev/include
    cp -r ${bionic}/libc/include/. $dev/include/
    chmod -R u+w $dev/include
    for part in asm-generic drm linux misc mtd rdma scsi sound video xen; do
      cp -r ${bionic}/libc/kernel/uapi/$part $dev/include/
    done
    chmod -R u+w $dev/include
    cp -r ${bionic}/libc/kernel/android/uapi/linux/. $dev/include/linux/
    cp -r ${bionic}/libc/kernel/android/scsi/scsi/. $dev/include/scsi/
    cp -r ${bionic}/libc/kernel/uapi/asm-arm64/asm $dev/include/
    cp ${logging}/liblog/include/android/log.h $dev/include/android/
  '';

  buildStubs = stubs (ours // { inherit libraries; });
  buildStartupObjects = startupObjects (
    ours
    // {
      headers = "$dev/include";
      ld = "${prefix}ld";
    }
  );

  buildPhase = ''
    mkdir -p $out/lib
    # The startup objects end up in what is linked with them.
    cp ${bionic}/libc/NOTICE $out/
    # ndkstubgen's names for the API levels that have no number yet; none is
    # needed for a numbered one.
    echo '{}' > api-levels.json
    eval "$installHeaders"
    eval "$buildStubs"
    eval "$buildStartupObjects"
  '';
  dontInstall = true;
  # The outputs are for the phone; the tools of this machine have nothing
  # to do to them.
  dontFixup = true;

  passthru = {
    inherit libraries stubs startupObjects;
    source = bionic;
  };

  meta = {
    description = "Android's libc, as headers, link-time stubs and startup objects";
    homepage = "https://android.googlesource.com/platform/bionic/";
    license = [
      lib.licenses.bsd3
      lib.licenses.asl20
    ];
  };
}
