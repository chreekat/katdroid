# C for the phone, compiled by the base alone, run in an emulator with
# Android's real libc.
{
  stdenv,
  buildPackages,
  android-runtime,
}:
let
  cc = stdenv.cc;
  tool = tool: "${cc.bintools}/bin/${cc.targetPrefix}${tool}";
  library = buildPackages.callPackage ../c { inherit cc; };
in
buildPackages.runCommand "native" { } ''
  ${cc}/bin/${cc.targetPrefix}cc -std=c17 -O1 -Wall -Werror \
    -I${buildPackages.callPackage ../../base/jni.nix { }} \
    -Wl,--dynamic-linker=${android-runtime}/linker64 -Wl,-rpath,${android-runtime} \
    -o program ${./program.c} -ldl -lm
  ${stdenv.hostPlatform.emulator buildPackages} program ${library}/lib/arm64-v8a/libanswer-jni.so

  # Play takes no library whose segments are not aligned to 16 KB, and a phone
  # with such pages does not load it.
  for file in program ${library}/lib/arm64-v8a/*.so; do
    ${tool "readelf"} -lW $file | awk -v file=$file '
      $1 == "LOAD" { found = 1; if (strtonum($NF) % 16384) { print file ": " $0; bad = 1 } }
      END { exit bad || !found }'
  done
  touch $out
''
