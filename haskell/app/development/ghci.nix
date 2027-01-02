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
  ghcFlags,
}:
let
  target = haskellPackages.ghcWithPackages packages;
  native = haskellPackages.buildHaskellPackages.ghc;
  setpriv = lib.getExe' buildPackages.util-linux "setpriv";
  # In a session of its own: ghcid sends an interrupt to all of GHCi's when a
  # file is saved while code runs. GHC survives that; the proxy does not.
  proxy = buildPackages.writeShellScript "iserv-proxy" ''
    exec ${lib.getExe' buildPackages.util-linux "setsid"} \
      ${haskellPackages.buildHaskellPackages.iserv-proxy}/bin/iserv-proxy "$@"
  '';
in
assert native.version == haskellPackages.ghc.version;
buildPackages.writeShellScriptBin "readydroid-ghci" ''
  # Ends with what started it: ghcid can be killed without a word to GHCi.
  if [ "''${READYDROID_GHCI-}" != $$ ]; then
    export READYDROID_GHCI=$$
    exec ${setpriv} --pdeathsig TERM "$0" "$@"
  fi

  if ! { exec 8<>/dev/tcp/127.0.0.1/7012 9<>/dev/tcp/127.0.0.1/7011; } 2> /dev/null; then
    echo "readydroid-ghci: no newly started development build answers" >&2
    exit 1
  fi
  # What the app prints. GHCi's own words come on its own output.
  cat <&9 & out=$!
  cat <&8 >&2 & err=$!

  ${setpriv} --pdeathsig KILL \
    ${native}/lib/ghc-${native.version}/bin/ghc-${native.version} \
    -B$(echo ${target}/lib/*-ghc-*/lib) \
    --interactive -fexternal-interpreter -pgmi ${proxy} \
    -opti 127.0.0.1 -opti 7010 \
    -i. -i${../haskell} ${lib.escapeShellArgs ghcFlags} "$@" ${./Reload.hs} <&0 8>&- 9>&- & ghc=$!

  # GHC was once seen to take all of a machine's memory, for no known cause.
  # Its own limit, +RTS -M, can leave it waiting for ever without a word.
  limit=''${READYDROID_GHCI_MEMORY:-4096}
  while sleep 0.5 && status=$(cat /proc/$ghc/status 2> /dev/null); do
    kilobytes=0
    while read -r key value _; do
      case $key in VmRSS: | VmSwap:) kilobytes=$((kilobytes + value)) ;; esac
    done <<< "$status"
    if [ $((kilobytes / 1024)) -gt "$limit" ]; then
      echo "readydroid-ghci: stopped GHC, as it took more than $limit MB of memory (READYDROID_GHCI_MEMORY)" \
        | tee -a "''${READYDROID_GHCI_LOG:-/dev/null}" >&2
      kill -KILL $ghc
    fi
  done & watch=$!
  trap 'kill $ghc $out $err $watch 2> /dev/null' EXIT
  trap 'exit 143' TERM
  trap : INT
  while kill -0 $ghc 2> /dev/null; do wait $ghc; status=$?; done
  exit "$status"
''
