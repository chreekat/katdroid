{
  description = "katdroid: a from-source, redistributable toolchain for building Android apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  # Holds what this flake builds; bin/cache-push fills it.
  nixConfig = {
    extra-substituters = [ "https://katdroid.cachix.org" ];
    extra-trusted-public-keys = [ "katdroid.cachix.org-1:yoH55WQfq+OknjbmG/+jgN0qVg1RlIxcDyFGjhad55w=" ];
  };

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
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

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          # For bin/cache-push
          pkgs.cachix
        ];
      };
    };
}
