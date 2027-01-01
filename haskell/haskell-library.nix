# A shared library of Haskell, with the libraries it needs that a phone does
# not have: what an app puts in its APK to call Haskell.
{
  lib,
  stdenv,
  buildPackages,
  bionic,
  callPackage,
  gmp,
  haskellPackages,
  libffi,
  numactl,
  # lib${name}.so.
  name,
  # Haskell modules, and C files that go with them, which may include jni.h.
  sources,
  # Of Hackage, given haskellPackages.
  packages ? (_: [ ]),
  # C functions that it must have for the app to call.
  exports,
  # Further flags for GHC.
  flags ? [ ],
}:
let
  ghc = haskellPackages.ghcWithPackages packages;
  tool = tool: "${stdenv.cc.bintools}/bin/${stdenv.cc.targetPrefix}${tool}";
  # Where the libraries GHC's runtime needs are.
  libraries = map (package: "${lib.getLib package}/lib") [
    gmp
    libffi
    numactl
  ];
  # Compiles in the current directory, where what GHC makes stays, to the file
  # given. More flags can follow it.
  compile = output: ''
    mkdir -p build
    ${lib.concatMapStrings (source: "ln -sf ${source} ${baseNameOf source}\n") sources}
    ${ghc}/bin/${stdenv.hostPlatform.config}-ghc \
      -shared -flink-rts -threaded -no-hs-main -O1 \
      -fexternal-interpreter -pgmi ${callPackage ./run-splices.nix { }} \
      -outputdir build \
      -optc-I${buildPackages.callPackage ../base/jni.nix { }} \
      -optl-Wl,-soname,lib${name}.so \
      -optl-Wl,--strip-all \
      -o ${output} \
      ${toString (map baseNameOf sources ++ flags)}'';
in
buildPackages.runCommand "lib${name}" { passthru = { inherit compile; }; } ''
  mkdir -p $out/lib $out/licenses
  ${compile "$out/lib/lib${name}.so"}

  needed() {
    ${tool "readelf"} -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p'
  }
  defined() {
    ${tool "nm"} -D --defined-only "$@" | sed -n 's/.* [A-Za-z] \([^@]*\).*/\1/p'
  }

  # Each library needed is the phone's, or is copied beside the one that
  # needs it; an APK carries only names that end in .so.
  pending=($out/lib/lib${name}.so)
  while [ ''${#pending[@]} -gt 0 ]; do
    library=''${pending[0]}
    pending=("''${pending[@]:1}")
    for needed in $(needed "$library"); do
      [ -e ${bionic}/lib/$needed ] || [ -e $out/lib/$needed ] && continue
      [[ $needed == *.so ]]
      for directory in ${toString libraries}; do
        if [ -e $directory/$needed ]; then
          cp -L $directory/$needed $out/lib/
          pending+=($out/lib/$needed)
        fi
      done
      [ -e $out/lib/$needed ]
    done
  done

  # The linker lets a shared library leave symbols undefined; the phone's
  # does not, so each must be in a library that is loaded.
  defined $out/lib/*.so ${bionic}/lib/*.so | sort -u > provided
  ${tool "nm"} -D --undefined-only $out/lib/lib${name}.so \
    | sed -n 's/^ *U \([^@]*\).*/\1/p' | sort -u > wanted
  comm -23 wanted provided > missing
  if [ -s missing ]; then
    echo "undefined in lib${name}.so and in no library it loads:"
    cat missing
    exit 1
  fi
  for export in hs_init ${toString exports}; do
    grep -qx $export provided
  done

  # Those of all that is now in the libraries, and of the packages of GHC's
  # that are not. LLVM's runtime is there too, but its license asks for no
  # notice in what is compiled with it. Bionic's part is the startup objects.
  license() {
    mkdir -p $out/licenses/$1
    cp -r --no-preserve=mode "''${@:2}" $out/licenses/$1
  }
  for source in ${gmp.src} ${libffi.src}; do tar xf $source; done
  license gmp gmp-*/COPYING*
  license libffi libffi-*/LICENSE
  license numactl ${numactl.src}/LICENSE*
  license bionic ${bionic.source}/libc/NOTICE
  license ghc ${haskellPackages.ghc.src}/LICENSE
  find -L ${haskellPackages.ghc.src}/libraries -maxdepth 3 -name 'LICENSE*' > files
  if [ -d ${ghc}/share/doc ]; then
    find -L ${ghc}/share/doc -iname 'LICENSE*' -o -iname 'COPYING*' >> files
  fi
  while read -r file; do
    license $(basename $(dirname $file)) $file
  done < files
''
