# Compiles an app as for a release and runs it on the phone that adb reaches.
# For what interpreted code is too slow for. What GHC made stays in the user's
# cache, so only the modules that changed are compiled again.
{
  lib,
  buildPackages,
  callPackage,
  name,
  # The app but for its Haskell.
  shell,
  # What haskell-library.nix gives as `compile`.
  compile,
}:
let
  phone = callPackage ../../../base/start.nix { };
in
buildPackages.writeShellScriptBin "${name}-quick" ''
  set -euo pipefail
  haskell=$(realpath "''${1:-.}")
  # One for each directory: GHC would take a module of one for the other's.
  build=''${XDG_CACHE_HOME:-$HOME/.cache}/katdroid/${name}-$(echo "$haskell" | cksum | cut -d ' ' -f 1)
  mkdir -p "$build"
  cd "$build"

  mkdir -p lib/arm64-v8a
  ${compile "lib/arm64-v8a/libapp.so"} "-i$haskell"
  cp --no-preserve=mode ${shell} app.apk
  ${lib.getExe buildPackages.zip} -q app.apk lib/arm64-v8a/libapp.so
  ${shell.sign} app.apk
  ${phone.install} app.apk
  ${phone.start} app.apk
''
