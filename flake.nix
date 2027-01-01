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
      # For what the base layer gives, which GHC must not get into.
      base = import nixpkgs {
        inherit system;
        crossSystem = nixpkgs.lib.systems.examples.aarch64-android;
        overlays = [
          self.overlays.base
          (
            _: prev:
            nixpkgs.lib.optionalAttrs prev.stdenv.hostPlatform.isAndroid {
              haskellPackages = throw "the base layer takes nothing of Haskell";
            }
          )
        ];
      };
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
      apk =
        app:
        pkgs.callPackage ./haskell/apk.nix (
          {
            androidJar = "${self.packages.${system}.android-jar}/android.jar";
            minApiLevel = "30";
            targetApiLevel = "36";
          }
          // app
        );
      haskellApp = app: cross.callPackage ./haskell/app ({ inherit apk; } // app);
      gps = import ./test/gps { inherit haskellApp; };
      maplibre = pkgs.callPackage ./test/map/maplibre.nix { };
      map = pkgs.callPackage ./test/map { inherit haskellApp maplibre; };
      googleAndroidJar = "${builtins.head google.platforms}/libexec/android-sdk/platforms/android-36/android.jar";
    in
    {
      overlays = {
        # The C compiler and its libc.
        base = import ./base/overlay.nix;
        # GHC and packages from Hackage, on top of the base.
        haskell = import ./haskell/overlay.nix;
        default = nixpkgs.lib.composeExtensions self.overlays.base self.overlays.haskell;
      };

      lib.${system} = {
        # Makes an app from its Haskell and Java: see haskell/app/default.nix.
        inherit haskellApp;
        # For an app with a map: see test/map/maplibre.nix.
        inherit maplibre;
      };

      packages.${system} = {
        # The libc the compiler links against.
        bionic = base.bionic;
        # The C compiler for the phone.
        cc = base.stdenv.cc;
        # A program built with it, to show that it links.
        hello = base.hello;
        # The GHC that cross-compiles to the phone.
        ghc = cross.haskellPackages.ghc;
        # A Haskell shared library built with it.
        haskell-library = cross.callPackage ./haskell/haskell-library.nix {
          name = "answer";
          sources = [ ./test/Answer.hs ];
          exports = [ "katdroid_answer" ];
        };
        # What an app is compiled against: the classes of Android's API,
        # empty, and the platform's resources.
        android-jar = pkgs.callPackage ./base/android-jar { };
        # What ANDROID_HOME is to point at for Gradle to build an app.
        android-sdk = pkgs.callPackage ./base/sdk { androidJar = self.packages.${system}.android-jar; };
        # An app that shows what the Haskell library answers.
        test-app = apk {
          name = "katdroid-answer";
          # For bin/phone-check to run something as this app.
          linkFlags = [ "--debug-mode" ];
          source = ./test/app;
          native = answer;
        };
        # The same answer from C, with no Haskell in it.
        c-app = apk {
          name = "katdroid-c";
          linkFlags = [ "--rename-manifest-package katdroid.c" ];
          source = ./test/app;
          native = pkgs.callPackage ./test/c { cc = base.stdenv.cc; };
        };
        # The same with Kotlin and Compose, built by Gradle.
        gradle-app = pkgs.callPackage ./test/gradle-app {
          androidSdk = self.packages.${system}.android-sdk;
          inherit answer;
        };
        # An app that does all in Haskell: it shows where the phone is and
        # keeps that in SQLite.
        gps-app = gps.release;
        # The same for development, and what puts it on the phone and runs its
        # Haskell there after each save: `nix run .#gps-ghcid test/gps/haskell`.
        gps-app-dev = gps.development;
        gps-ghcid = gps.ghcid;
        # Compiles it as for a release, but only the modules that changed:
        # `nix run .#gps-quick test/gps/haskell`.
        gps-quick = gps.quick;
        # An app with resources, assets and an Android library: MapLibre.
        map-app = map.release;
        map-ghcid = map.ghcid;
        # For bin/phone-check: whether an app is let in where adb is.
        connect = pkgs.runCommand "connect" { } ''
          mkdir -p $out/bin
          ${cross.stdenv.cc}/bin/${cross.stdenv.cc.targetPrefix}cc ${./test/loop/connect.c} -o $out/bin/connect
        '';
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
              -fexternal-interpreter -pgmi ${cross.callPackage ./haskell/run-splices.nix { }} \
              -optl-Wl,--dynamic-linker=${cross.android-runtime}/linker64 \
              -optl-Wl,-rpath,${cross.android-runtime} \
              ${./test/Packages.hs}
            ${cross.stdenv.hostPlatform.emulator pkgs} program
            touch $out
          '';

        # An edit of an app's Haskell runs in the app at once, and what allows
        # that is in no release.
        feedback-loop = cross.callPackage ./test/loop { app = gps; };

        # An app has the version it is given, and is signed with its own key
        # and no longer with the test key.
        own-key =
          let
            app = apk {
              name = "own-key";
              source = ./test/app;
              native = answer;
              versionCode = 7;
              versionName = "1.2 beta";
            };
          in
          pkgs.runCommand "own-key"
            {
              nativeBuildInputs = [
                pkgs.aapt
                pkgs.apksigner
                pkgs.jdk_headless
              ];
            }
            ''
              keytool -genkeypair -keystore key -storepass secret -keyalg RSA -dname CN=own
              ${pkgs.lib.getExe app.withOwnKey} --ks key --ks-pass pass:secret --out app.apk
              if ${pkgs.lib.getExe app.withOwnKey} --ks key --ks-pass pass:secret; then exit 1; fi
              aapt2 dump badging app.apk | grep "versionCode='7' versionName='1.2 beta'"
              apksigner verify --print-certs app.apk > signers
              grep "certificate DN: CN=own$" signers
              [ $(grep -c "certificate DN" signers) = 1 ]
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
                # base/android-jar/overrides.txt.
                ^\+ .* \(inherited\) (parameter [0-9]+ )?@.*(NonNull|Nullable);
                # Of methods of a deprecated class: using the class warns,
                # calling them does not.
                ^\+ .* \(inherited\) (deprecated|@Ljava/lang/Deprecated;)
                # A subclass that lacks the method compiles.
                ^\+ java/util/AbstractSequentialList listIterator\(I\).* \(inherited\) abstract$
              '';
            }
            ''
              java ${./base/android-jar/CompareApi.java} \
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
