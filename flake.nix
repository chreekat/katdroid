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
        # The libc the compiler links against.
        bionic = cross.bionic;
        # The C compiler for the phone.
        cc = cross.stdenv.cc;
        # A program built with it, to show that it links.
        hello = cross.hello;
        # The GHC that cross-compiles to the phone.
        ghc = cross.haskellPackages.ghc;
        # A Haskell shared library built with it, to show that it links one
        # a C program can call into.
        haskell-library =
          pkgs.runCommand "libanswer" { nativeBuildInputs = [ cross.stdenv.cc.bintools ]; }
            ''
              mkdir -p $out/lib build
              ${cross.haskellPackages.ghc}/bin/${cross.stdenv.hostPlatform.config}-ghc \
                -shared -threaded -no-hs-main -O1 \
                -outputdir build \
                -optl-Wl,-soname,libanswer.so \
                -o $out/lib/libanswer.so \
                ${./test/Answer.hs}
              ${cross.stdenv.cc.targetPrefix}nm -D $out/lib/libanswer.so > symbols
              grep -q ' T katdroid_answer$' symbols
              # An APK carries only libraries whose names end in .so.
              ${cross.stdenv.cc.targetPrefix}readelf -d $out/lib/libanswer.so > dynamic
              ! grep NEEDED dynamic | grep -v '\.so]$'
            '';
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          # For bin/cache-push
          pkgs.cachix
        ];
      };
    };
}
