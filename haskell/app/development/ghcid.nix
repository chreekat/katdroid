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
let
  phone = callPackage ../../start.nix { };
  # GHCi for an app of its own, as an app serves one GHCi only: ghcid starts
  # another when one has died or hangs.
  session = buildPackages.writeShellScript "${name}-session" ''
    set -euo pipefail
    adb=${lib.getExe' buildPackages.android-tools "adb"}
    name=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
    ${phone.start} ${development} "$name"
    # Until the app listens: adb takes a connection whether it does or not.
    listens() { $adb shell cat /proc/net/unix | grep "@readydroid-$name-stderr" > /dev/null; }
    for _ in $(seq 200); do listens && break; sleep 0.1; done
    listens || { echo "the app does not listen" >&2; exit 1; }
    $adb forward tcp:7010 "localabstract:readydroid-$name-ghci" > /dev/null
    $adb forward tcp:7011 "localabstract:readydroid-$name-stdout" > /dev/null
    $adb forward tcp:7012 "localabstract:readydroid-$name-stderr" > /dev/null
    exec ${lib.getExe ghci} "$@"
  '';
in
buildPackages.writeShellScriptBin "${name}-ghcid" ''
  set -euo pipefail
  adb=${lib.getExe' buildPackages.android-tools "adb"}
  if [ $# -gt 0 ] && [ -d "$1" ]; then
    cd "$1"
    shift
  fi

  ${phone.install} ${development}
  # ghcid does not show what GHCi's wrapper says when it stops GHC.
  READYDROID_GHCI_LOG=$(mktemp)
  export READYDROID_GHCI_LOG
  tail -n 0 -f "$READYDROID_GHCI_LOG" >&2 & log=$!
  trap 'for port in 7010 7011 7012; do $adb forward --remove tcp:$port; done 2> /dev/null
    kill $log
    rm "$READYDROID_GHCI_LOG"' EXIT
  ${lib.getExe (buildPackages.callPackage ./ghcid-fork.nix { })} \
    -c "$(printf '%q ' ${session} "$@")" --test Reload.reload
''
