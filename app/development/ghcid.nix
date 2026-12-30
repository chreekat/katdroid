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

  for port in 7010 7011 7012; do $adb forward tcp:$port tcp:$port > /dev/null; done
  trap 'for port in 7010 7011 7012; do $adb forward --remove tcp:$port; done' EXIT
  ${callPackage ./start.nix { }} ${development}
  # Until the app listens: adb takes a connection whether it does or not.
  until $adb shell cat /proc/net/tcp | grep ' 0100007F:1B64 .* 0A ' > /dev/null; do sleep 0.1; done

  ${lib.getExe buildPackages.haskellPackages.ghcid} \
    -c "$(printf '%q ' ${lib.getExe ghci} "$@")" --test Reload.reload
''
