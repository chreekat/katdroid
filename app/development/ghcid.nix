# Runs an app on the phone that adb reaches, and again after each save of its
# Haskell, which is in the directory given or the one it is run from. More
# arguments go to GHC.
{
  lib,
  buildPackages,
  callPackage,
  name,
  development,
  ghci,
}:
buildPackages.writeShellScriptBin "${name}-ghcid" ''
  set -euo pipefail
  adb=${lib.getExe' buildPackages.android-tools "adb"}
  if [ $# -gt 0 ] && [ -d "$1" ]; then
    cd "$1"
    shift
  fi

  # ghcid does not show what GHCi's wrapper said last.
  export KATDROID_GHCI_LOG=''${XDG_CACHE_HOME:-$HOME/.cache}/katdroid/ghci.log
  mkdir -p "$(dirname "$KATDROID_GHCI_LOG")"
  : > "$KATDROID_GHCI_LOG"
  trap 'cat "$KATDROID_GHCI_LOG"' EXIT

  name=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
  ${callPackage ./start.nix { }} ${development} "$name"
  # Until the app listens: adb takes a connection whether it does or not.
  listens() { $adb shell cat /proc/net/unix | grep "@katdroid-$name-stderr" > /dev/null; }
  for _ in $(seq 200); do listens && break; sleep 0.1; done
  listens || { echo "the app does not listen" >&2; exit 1; }
  trap 'for port in 7010 7011 7012; do $adb forward --remove tcp:$port; done 2> /dev/null
    cat "$KATDROID_GHCI_LOG"' EXIT
  $adb forward tcp:7010 "localabstract:katdroid-$name-ghci" > /dev/null
  $adb forward tcp:7011 "localabstract:katdroid-$name-stdout" > /dev/null
  $adb forward tcp:7012 "localabstract:katdroid-$name-stderr" > /dev/null

  ${lib.getExe buildPackages.haskellPackages.ghcid} \
    -c "$(printf '%q ' ${lib.getExe ghci} "$@")" --test Reload.reload
''
