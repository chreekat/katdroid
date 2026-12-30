{
  description = "katdroid: a from-source, redistributable toolchain for building Android apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  # Holds what this flake builds; bin/cache-push fills it.
  nixConfig = {
    extra-substituters = [ "https://katdroid.cachix.org" ];
    extra-trusted-public-keys = [
      "katdroid.cachix.org-1:yoH55WQfq+OknjbmG/+jgN0qVg1RlIxcDyFGjhad55w="
    ];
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
      # Google's, under a license that forbids passing it on: for comparing
      # with, and never for bin/cache-push.
      google =
        (import nixpkgs {
          inherit system;
          config.allowUnfree = true;
          config.android_sdk.accept_license = true;
        }).androidenv.composeAndroidPackages
          {
            platformVersions = [ "36" ];
            includeNDK = false;
            includeEmulator = false;
            includeSystemImages = false;
          };
      # The Haskell library as the test apps carry it.
      answer = pkgs.callPackage ./test/jni {
        cc = cross.stdenv.cc;
        haskellLibrary = self.packages.${system}.haskell-library;
      };
      googleAndroidJar = "${builtins.head google.platforms}/libexec/android-sdk/platforms/android-36/android.jar";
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
        # A Haskell shared library built with it, with the libraries it
        # needs that a phone does not have: what an app would put in an APK
        # to call Haskell from C.
        haskell-library =
          let
            tool = name: "${cross.stdenv.cc.bintools}/bin/${cross.stdenv.cc.targetPrefix}${name}";
            # Where the libraries GHC's runtime needs are, built for the phone.
            libraries = map (package: "${nixpkgs.lib.getLib package}/lib") [
              cross.gmp
              cross.libffi
              cross.numactl
            ];
          in
          pkgs.runCommand "libanswer" { } ''
            mkdir -p $out/lib $out/licenses build
            ${cross.haskellPackages.ghc}/bin/${cross.stdenv.hostPlatform.config}-ghc \
              -shared -flink-rts -threaded -no-hs-main -O1 \
              -outputdir build \
              -optl-Wl,-soname,libanswer.so \
              -o $out/lib/libanswer.so \
              ${./test/Answer.hs}

            needed() {
              ${tool "readelf"} -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p'
            }
            defined() {
              ${tool "nm"} -D --defined-only "$@" | sed -n 's/.* [A-Za-z] \([^@]*\).*/\1/p'
            }

            # Each library needed is the phone's, or is copied beside the
            # one that needs it; an APK carries only names that end in .so.
            pending=($out/lib/libanswer.so)
            while [ ''${#pending[@]} -gt 0 ]; do
              library=''${pending[0]}
              pending=("''${pending[@]:1}")
              for name in $(needed "$library"); do
                [ -e ${cross.bionic}/lib/$name ] || [ -e $out/lib/$name ] && continue
                [[ $name == *.so ]]
                for directory in ${toString libraries}; do
                  if [ -e $directory/$name ]; then
                    cp -L $directory/$name $out/lib/
                    pending+=($out/lib/$name)
                  fi
                done
                [ -e $out/lib/$name ]
              done
            done

            # The linker lets a shared library leave symbols undefined; the
            # phone's does not, so each must be in a library that is loaded.
            defined $out/lib/*.so ${cross.bionic}/lib/*.so | sort -u > provided
            ${tool "nm"} -D --undefined-only $out/lib/libanswer.so \
              | sed -n 's/^ *U \([^@]*\).*/\1/p' | sort -u > wanted
            comm -23 wanted provided > missing
            if [ -s missing ]; then
              echo "undefined in libanswer.so and in no library it loads:"
              cat missing
              exit 1
            fi
            grep -qx katdroid_answer provided
            grep -qx hs_init provided

            # Those of all that is now in the libraries, but for LLVM's
            # runtime: its license asks for no notice in what is compiled
            # with it. Bionic's part is the startup objects.
            license() {
              mkdir $out/licenses/$1
              cp -r --no-preserve=mode "''${@:2}" $out/licenses/$1
            }
            for source in ${cross.gmp.src} ${cross.libffi.src}; do tar xf $source; done
            license gmp gmp-*/COPYING*
            license libffi libffi-*/LICENSE
            license numactl ${cross.numactl.src}/LICENSE*
            license bionic ${cross.bionic.source}/libc/NOTICE
            license ghc ${cross.haskellPackages.ghc.src}/LICENSE
            for package in base ghc-bignum ghc-internal ghc-prim; do
              license $package ${cross.haskellPackages.ghc.src}/libraries/$package/LICENSE
            done
          '';
        # What an app is compiled against: the classes of Android's API,
        # empty, and the platform's resources.
        android-jar = pkgs.callPackage ./android-jar { };
        # What ANDROID_HOME is to point at for Gradle to build an app.
        android-sdk = pkgs.callPackage ./sdk { androidJar = self.packages.${system}.android-jar; };
        # An app that shows what the Haskell library answers.
        test-app = pkgs.callPackage ./test/app {
          androidJar = "${self.packages.${system}.android-jar}/android.jar";
          inherit answer;
          minApiLevel = "30";
          targetApiLevel = "36";
        };
        # The same with Kotlin and Compose, built by Gradle.
        gradle-app = pkgs.callPackage ./test/gradle-app {
          androidSdk = self.packages.${system}.android-sdk;
          inherit answer;
        };
      };

      checks.${system} = {
        # Packages from Hackage build, and run in an emulator with Android's
        # real libc.
        haskell-packages =
          let
            ghc = cross.haskellPackages.ghcWithPackages (packages: [
              packages.aeson
              packages.direct-sqlite
              packages.vector
            ]);
          in
          pkgs.runCommand "haskell-packages" { } ''
            ${ghc}/bin/${cross.stdenv.hostPlatform.config}-ghc -Wall -outputdir . -o program \
              -fexternal-interpreter -pgmi ${cross.callPackage ./run-splices.nix { }} \
              -optl-Wl,--dynamic-linker=${cross.android-runtime}/linker64 \
              -optl-Wl,-rpath,${cross.android-runtime} \
              ${./test/Packages.hs}
            ${cross.stdenv.hostPlatform.emulator pkgs} program
            touch $out
          '';

        # A stub library lacking a symbol fails only when a program that
        # wants the symbol is linked. Bionic does not take symbols away, so
        # each one in an older release's libraries, here those nixpkgs
        # takes as binaries from AOSP, is in ours.
        bionic-symbols =
          let
            older =
              (import nixpkgs {
                inherit system;
                crossSystem = nixpkgs.lib.systems.examples.aarch64-android;
              }).bionic;
            # Dropped from the NDK since: BSD names for strtoll and strtoull.
            dropped = [
              "strtoq"
              "strtouq"
            ];
          in
          pkgs.runCommand "bionic-symbols" { } ''
            defined() {
              ${pkgs.llvm}/bin/llvm-nm -D --defined-only "$1" | sed -n 's/.* [A-Za-z] \([^@]*\).*/\1/p' | sort -u
            }
            printf '%s\n' ${toString dropped} | sort > dropped
            for library in libc.so libm.so libdl.so liblog.so; do
              defined ${older}/lib/$library > theirs
              defined ${cross.bionic}/lib/$library > ours
              comm -23 theirs ours | comm -23 - dropped > missing
              if [ -s missing ]; then
                echo "in the older $library and not in ours:"
                cat missing
                exit 1
              fi
            done
            touch $out
          '';

        # An app can call on our android.jar as on Google's, but for the
        # differences listed here, which the text of the API does not tell of.
        android-api =
          pkgs.runCommand "android-api"
            {
              nativeBuildInputs = [ pkgs.jdk25_headless ];
              known = pkgs.writeText "known-differences" ''
                # For Android's own view inspector, which looks on the phone.
                @Landroid/view/ViewDebug\$
                # These override methods that the parent class hides from
                # apps, and the text leaves them out.
                ^\+ android/net/.*NetworkSpecifier (canBeSatisfiedBy|redact)\(
                # Google's say that null has been possible only recently,
                # which makes it a warning in Kotlin and not an error.
                ^. android/media/MediaCodecInfo\$CodecCapabilities get(Audio|Encoder|Video)Capabilities\(.*Nullable;
                # The text leaves out a method declared again only to say
                # more of null than the parent class does, so Kotlin does not
                # know of it. What would say the contrary is in
                # android-jar/overrides.txt.
                ^\+ .* \(inherited\) (parameter [0-9]+ )?@.*(NonNull|Nullable);
                # Of methods of a deprecated class: using the class warns,
                # calling them does not.
                ^\+ .* \(inherited\) (deprecated|@Ljava/lang/Deprecated;)
                # A subclass that lacks the method compiles.
                ^\+ java/util/AbstractSequentialList listIterator\(I\).* \(inherited\) abstract$
              '';
            }
            ''
              java ${./android-jar/CompareApi.java} \
                ${self.packages.${system}.android-jar}/android.jar ${googleAndroidJar} > differences || true
              grep -v '^ *#' $known > patterns
              if grep -vEf patterns differences; then exit 1; fi
              [ -s differences ]
              touch $out
            '';

        # The resources are Google's: the same names, ids, visibility, values
        # and files, but for what is in one language. Ours has the pseudo-language
        # en-XC and some more countries, and words 38 translations otherwise.
        android-resources =
          pkgs.runCommand "android-resources"
            {
              nativeBuildInputs = [
                pkgs.aapt
                pkgs.unzip
              ];
            }
            ''
                  contents() {
                    aapt2 dump resources "$1" | awk '
                      /^ *(type|resource) / { translation = 0 }
                      /^ *\([^)]*\) / {
                        translation = 0
                        split(substr($1, 2, length($1) - 2), parts, "-")
                        for (i in parts)
                          if (parts[i] ~ /^[a-z][a-z][a-z]?$/ && parts[i] != "car") translation = 1
                      }
                      !translation
                    '
                    # The checksum and name of each file.
                    unzip -v "$1" \
                      | awk '$8 ~ /^(res|assets)\/.*[^\/]$/ && $8 !~ /^res\/raw-rm\// { print $7, $8 }' \
                      | LC_ALL=C sort
                  }
                  contents ${self.packages.${system}.android-jar}/android.jar > ours
                  contents ${googleAndroidJar} > theirs
                  [ $(grep -c '^ *resource ' theirs) -gt 10000 ]
                  diff ours theirs
              touch $out
            '';
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          # For bin/cache-push
          pkgs.cachix
          # For bin/maven-lock
          pkgs.jq
          pkgs.maven
          # For bin/phone-check
          pkgs.android-tools
        ];
      };
    };
}
