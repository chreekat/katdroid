# For GHC's -pgmi, next to -fexternal-interpreter, when it is run without
# Cabal: haskellPackages give Cabal a script like it.
{
  buildPackages,
  haskellPackages,
  stdenv,
}:
buildPackages.writeShellScript "run-splices" ''
  exec ${haskellPackages.buildHaskellPackages.iserv-proxy}/bin/iserv-proxy "$@" \
    --pipe ${stdenv.hostPlatform.emulator buildPackages} \
    ${haskellPackages.iserv-proxy}/bin/iserv-proxy-interpreter tmp --stdio
''
