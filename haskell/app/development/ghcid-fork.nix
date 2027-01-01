# ghcid as chreekat's fork has it. Unlike the released one it goes on when GHCi
# dies, starting it anew at the next save, and ends GHCi when it is ended.
{
  fetchFromGitHub,
  haskell,
  haskellPackages,
}:
haskell.lib.overrideCabal (haskell.lib.justStaticExecutables haskellPackages.ghcid) (released: {
  version = "1.0.0-unstable-2026-11-24";
  src = fetchFromGitHub {
    owner = "chreekat";
    repo = "ghcid";
    rev = "78fd2190e8f5f94a3d17d7f2605db23183d0efb2";
    hash = "sha256-bApuC2yEIsf8+smZNK16P6fgU/X6bm5AVtNYTZXHFvo=";
  };
  revision = null;
  editedCabalFile = null;
  # Its tests run GHCi at length.
  doCheck = false;
  executableHaskellDepends = released.executableHaskellDepends or [ ] ++ [
    haskellPackages.cryptohash-sha256
    haskellPackages.microaeson
  ];
})
