# What the NDK's compiler takes of Android, laid out as in Google's NDK:
# headers, and for each API level the libraries to link against and the
# startup objects.
{
  lib,
  stdenvNoCC,
  callPackage,
  writeText,
  python3,
  lld_21,
  clang,
  bionic,
  # Of numbers, oldest first.
  apiLevels,
  # The directory for what depends on the architecture.
  triple,
  # The text of android/ndk-version.h.
  versionHeader,
}:
let
  nativeApi = callPackage ./native-api.nix { };
  libraries =
    lib.mapAttrs (_: symbols: {
      inherit symbols;
      apiLevel = 21;
    }) (bionic.libraries // { "libstdc++" = "${bionic.source}/libc/libstdc++.map.txt"; })
    // nativeApi.libraries;

  # The symbol maps of later releases call some API levels by these names.
  apiNames = writeText "api-names.json" (
    builtins.toJSON {
      Q = 29;
      R = 30;
      S = 31;
      Sv2 = 32;
      Tiramisu = 33;
      UpsideDownCake = 34;
      VanillaIceCream = 35;
      Baklava = 36;
    }
  );
in
stdenvNoCC.mkDerivation {
  pname = "android-ndk-sysroot";
  inherit (bionic) version;

  # What follows is too long for the environment.
  __structuredAttrs = true;

  nativeBuildInputs = [
    clang
    lld_21
    python3
  ];

  installHeaders = ''
    include=$out/usr/include
    mkdir -p $include/${triple}
    cp -r ${bionic.dev}/include/. $include
    chmod -R u+w $include
    # Clang looks there as well.
    mv $include/asm $include/${triple}
    ${lib.concatStrings (
      lib.mapAttrsToList (directory: headers: ''
        cp -r --no-preserve=mode ${toString headers} $include/${directory}
      '') nativeApi.headers
    )}
    cp ${versionHeader} $include/android/ndk-version.h
    find $include -type f ! -name '*.h' ! -name '*.hpp' ! -name '*.cppm' -delete
  '';

  installLibraries = lib.concatMapStrings (
    apiLevel:
    let
      level = {
        apiLevel = toString apiLevel;
        out = "$out/usr/lib/${triple}/${toString apiLevel}";
        clang = "clang --target=${triple}${toString apiLevel}";
      };
    in
    ''
      mkdir -p ${level.out}
      ${bionic.stubs (
        level
        // {
          libraries = lib.mapAttrs (_: library: library.symbols) (
            lib.filterAttrs (_: library: library.apiLevel <= apiLevel) libraries
          );
        }
      )}
      ${bionic.startupObjects (
        level
        // {
          headers = "$out/usr/include -isystem $out/usr/include/${triple}";
          ld = "ld.lld";
        }
      )}
    ''
  ) apiLevels;

  buildCommand = ''
    cp ${apiNames} api-levels.json
    eval "$installHeaders"
    eval "$installLibraries"

    mkdir $out/NOTICES
    cp ${bionic}/NOTICE $out/NOTICES/bionic
    ${lib.concatStrings (
      lib.mapAttrsToList (name: source: ''
        mkdir $out/NOTICES/${name}
        (cd ${source} && find . \( -path '*/NOTICE' -o -path '*/LICENSE*' \) -type f \
          -exec cp --parents --no-preserve=mode -t $out/NOTICES/${name} {} +)
      '') nativeApi.sources
    )}
  '';

  passthru = { inherit libraries; };

  meta = {
    description = "Android's native API, as headers, link-time stubs and startup objects";
    homepage = "https://android.googlesource.com/platform/ndk/";
    license = [
      lib.licenses.asl20
      lib.licenses.bsd3
      lib.licenses.mit
      lib.licenses.icu
      lib.licenses.zlib
    ];
  };
}
