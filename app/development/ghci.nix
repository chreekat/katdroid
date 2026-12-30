# GHCi whose code runs in a development build that ports 7010 to 7012 of this
# machine lead to. Takes GHC's flags and modules, and finds the app's in the
# directory it is run from.
#
# It is this machine's GHC, told to use the libraries for the phone: the one
# that cross-compiles has no GHCi, and is otherwise the same program.
{
  lib,
  buildPackages,
  haskellPackages,
  packages,
}:
let
  target = haskellPackages.ghcWithPackages packages;
  native = haskellPackages.buildHaskellPackages.ghc;
  proxy = haskellPackages.buildHaskellPackages.iserv-proxy;
in
assert native.version == haskellPackages.ghc.version;
buildPackages.writeShellScriptBin "katdroid-ghci" ''
  # Ends with what started it: ghcid can be killed without a word to GHCi.
  if [ "''${KATDROID_GHCI-}" != $$ ]; then
    export KATDROID_GHCI=$$
    exec ${lib.getExe' buildPackages.util-linux "setpriv"} --pdeathsig TERM "$0" "$@"
  fi

  if ! { exec 8<>/dev/tcp/127.0.0.1/7012 9<>/dev/tcp/127.0.0.1/7011; } 2> /dev/null; then
    echo "katdroid-ghci: no newly started development build answers" >&2
    exit 1
  fi
  # What the app prints. GHCi's own words come on its own output.
  cat <&9 & out=$!
  cat <&8 >&2 & err=$!

  # GHCi was once seen to take all of a machine's memory, for no known cause.
  # At the limit it says "heap overflow" and stops what it was doing.
  ${lib.getExe' buildPackages.util-linux "setpriv"} --pdeathsig KILL \
    ${native}/lib/ghc-${native.version}/bin/ghc-${native.version} \
    -B$(echo ${target}/lib/*-ghc-*/lib) \
    +RTS -M''${KATDROID_GHCI_MEMORY:-4g} -RTS \
    --interactive -fexternal-interpreter -pgmi ${proxy}/bin/iserv-proxy \
    -opti 127.0.0.1 -opti 7010 \
    -i. -i${../haskell} "$@" ${./Reload.hs} <&0 8>&- 9>&- & ghc=$!
  trap 'kill $ghc $out $err 2> /dev/null' EXIT
  trap 'exit 143' TERM
  trap : INT
  while kill -0 $ghc 2> /dev/null; do wait $ghc; status=$?; done
  exit $status
''
