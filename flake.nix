{
  description = "katdroid: a from-source, redistributable toolchain for building Android apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      cross = import nixpkgs {
        inherit system;
        crossSystem = nixpkgs.lib.systems.examples.aarch64-android;
        overlays = [ self.overlays.default ];
      };
    in
    {
      overlays.default = import ./overlay.nix;

      packages.${system} = {
        # The C compiler for the phone.
        cc = cross.stdenv.cc;
        # A program built with it, to show that it links.
        hello = cross.hello;
        # The GHC that cross-compiles to the phone.
        ghc = cross.haskellPackages.ghc;
      };
    };
}
