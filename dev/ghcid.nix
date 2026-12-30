# Runs the app's modules, given as GHCi would be, in the development app that
# adb reaches, again after each save. It is this machine's GHC, told to
# use the libraries for the phone: the cross-compiling GHC has no GHCi, and is
# otherwise the same program. Both must be of the same version.
{
  buildPackages,
  haskellPackages,
  lib,
}:
let
  packages = haskellPackages.ghcWithPackages (packages: [
    packages.aeson
    packages.direct-sqlite
  ]);
  native = haskellPackages.buildHaskellPackages.ghc;
  proxy = haskellPackages.buildHaskellPackages.iserv-proxy;
in
assert native.version == haskellPackages.ghc.version;
buildPackages.writeShellScriptBin "dev-ghcid" ''
  # GHCi's own words come on its output, and what the app prints on these.
  if [ "''${1-}" = --ghci ]; then
    shift
    exec 8<>/dev/tcp/127.0.0.1/7012 9<>/dev/tcp/127.0.0.1/7011
    cat <&9 & out=$!
    cat <&8 >&2 & err=$!
    trap 'kill $out $err 2>/dev/null' EXIT
    ${native}/lib/ghc-${native.version}/bin/ghc-${native.version} \
      -B$(echo ${packages}/lib/*-ghc-*/lib) \
      --interactive -fexternal-interpreter -pgmi ${proxy}/bin/iserv-proxy \
      -opti 127.0.0.1 -opti 7010 "$@" 8>&- 9>&-
    exit
  fi
  exec ${lib.getExe buildPackages.haskellPackages.ghcid} \
    -c "$(printf '%q ' "$0" --ghci "$@")" --test Reload.reload
''
