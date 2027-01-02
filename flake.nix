{
  description = "readydroid: a from-source, redistributable toolchain for building Android apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  # Holds what this flake builds; bin/cache-push fills it.
  nixConfig = {
    extra-substituters = [ "https://readydroid.cachix.org" ];
    extra-trusted-public-keys = [
      "readydroid.cachix.org-1:p/O5RUsaDaUvVN2C9NOVuIEoXbrwfG786d/Qs6ICqaY="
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
      # An APK as the Play Store makes one of a bundle, but for all phones.
      fromBundle =
        bundle:
        pkgs.runCommand "bundled.apk"
          {
            nativeBuildInputs = [
              pkgs.bundletool
              pkgs.unzip
            ];
          }
          ''
            bundletool validate --bundle=${bundle} > /dev/null
            bundletool build-apks --bundle=${bundle} --output=app.apks --mode=universal \
              --aapt2=${pkgs.lib.getExe' pkgs.aapt "aapt2"} \
              --ks=${./haskell/test.keystore} --ks-pass=pass:katdroid --ks-key-alias=test
            unzip -p app.apks universal.apk > $out
          '';
      # What bin/haskell-check needs: nixpkgs' own, for this machine.
      haskellLayerTools = [
        pkgs.haskellPackages.ghc
        pkgs.jdk_headless
      ];
      onlyHaskellLayer = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.unions [
          ./haskell/app
          ./test/jvm
        ];
      };
      ndkChecks = pkgs.callPackage ./test/ndk {
        androidNdk = self.packages.${system}.android-ndk;
        androidRuntime = base.android-runtime;
      };
      # Other people's, for trying the SDK directory on.
      apps = pkgs.callPackage ./test/apps {
        androidSdk = self.packages.${system}.android-sdk;
        androidNdk = self.packages.${system}.android-ndk;
      };
      haskellApp = app: cross.callPackage ./haskell/app ({ inherit apk; } // app);
      gps = import ./test/gps { inherit haskellApp; };
      maplibre = pkgs.callPackage ./test/map/maplibre.nix { };
      map = pkgs.callPackage ./test/map { inherit haskellApp maplibre; };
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
          exports = [ "readydroid_answer" ];
        };
        # What an app is compiled against: the classes of Android's API,
        # empty, and the platform's resources. Of API level 36, which Google
        # Play wants apps to target, and of 37.
        android-jar = pkgs.callPackage ./base/android-jar { platform = "36"; };
        android-jar-37 = pkgs.callPackage ./base/android-jar { platform = "37.0"; };
        # What ANDROID_HOME is to point at for Gradle to build an app.
        android-sdk = pkgs.callPackage ./base/sdk {
          androidJars = [
            self.packages.${system}.android-jar
            self.packages.${system}.android-jar-37
          ];
        };
        # What ANDROID_NDK_HOME is to point at, and Gradle's ndkPath, to
        # build an app's C and C++.
        android-ndk = pkgs.callPackage ./base/ndk { inherit (base) bionic; };
        # An app that shows what the Haskell library answers.
        test-app = apk {
          name = "readydroid-answer";
          # For bin/phone-check to run something as this app.
          linkFlags = [ "--debug-mode" ];
          source = ./test/app;
          native = answer;
        };
        # The same answer from C, with no Haskell in it.
        c-app = apk {
          name = "readydroid-c";
          linkFlags = [ "--rename-manifest-package readydroid.c" ];
          source = ./test/app;
          native = pkgs.callPackage ./test/c { cc = base.stdenv.cc; };
        };
        # The same with Kotlin and Compose, built by Gradle.
        gradle-app = pkgs.callPackage ./test/gradle-app {
          androidSdk = self.packages.${system}.android-sdk;
          inherit answer;
        };
        # A project with .aidl files.
        aidl-app = pkgs.callPackage ./test/aidl-app { androidSdk = self.packages.${system}.android-sdk; };
        # A project with C++.
        cpp-app = pkgs.callPackage ./test/cpp-app {
          androidSdk = self.packages.${system}.android-sdk;
          androidNdk = self.packages.${system}.android-ndk;
        };
        bundled-app = fromBundle self.packages.${system}.gradle-app.bundle;
        bundled-gps-app = fromBundle gps.release.bundle;
        bundled-map-app = fromBundle map.release.bundle;
        inherit (apps)
          antennapod
          tusky
          k9
          termux
          organicmaps
          syncthing
          mullvad
          ;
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
        # The Haskell layer on its own, with nothing of the base: see
        # bin/haskell-check.
        haskell-layer = pkgs.runCommand "haskell-layer" { nativeBuildInputs = haskellLayerTools; } ''
          bash ${onlyHaskellLayer}/test/jvm/run.sh ${onlyHaskellLayer} work
          touch $out
        '';

        # What the base's C compiler makes runs, in an emulator.
        native = base.callPackage ./test/native { };

        # The NDK directory builds C and C++ by each of its build systems, and
        # what they make runs.
        inherit (ndkChecks) ndk-build ndk-cmake ndk-headers;

        # An SDK directory has what it takes to compile an app, for each
        # platform.
        sdk = pkgs.callPackage ./test/sdk {
          androidSdk = self.packages.${system}.android-sdk;
          platform = "36";
          apiLevel = "36";
        };
        sdk-37 = pkgs.callPackage ./test/sdk {
          androidSdk = self.packages.${system}.android-sdk;
          platform = "37.0";
          apiLevel = "37";
        };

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

        # An APK made from an app's bundle has the same in it as the app. The
        # bundle is signed with the app's own key.
        bundles =
          pkgs.runCommand "bundles"
            {
              nativeBuildInputs = [
                pkgs.aapt
                pkgs.jdk_headless
                pkgs.python3
              ];
            }
            ''
              same() {
                python3 -I ${./test/same-app.py} "$1" "$2"
                for apk in "$1" "$2"; do
                  aapt2 dump badging "$apk" > $(basename "$apk").badging
                  # bundletool adds one that lists the app's languages, and so
                  # changes how many there are.
                  aapt2 dump resources "$apk" | grep -vE 'xml/splits0|entryCount=' > $(basename "$apk").resources
                done
                diff $(basename "$1").badging $(basename "$2").badging
                diff $(basename "$1").resources $(basename "$2").resources
              }
              same ${gps.release} ${self.packages.${system}.bundled-gps-app}
              same ${map.release} ${self.packages.${system}.bundled-map-app}

              keytool -genkeypair -keystore key -storepass secret -keyalg RSA -dname CN=own -alias upload
              ${pkgs.lib.getExe gps.release.bundleWithOwnKey} -keystore key -storepass secret -signedjar app.aab upload
              if ${pkgs.lib.getExe gps.release.bundleWithOwnKey} -keystore key -storepass secret upload; then exit 1; fi
              jarsigner -verify -verbose -certs app.aab > signers
              grep "CN=own" signers
              grep "jar verified" signers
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
      };

      devShells.${system} = {
        default = pkgs.mkShell {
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
        # For bin/haskell-check
        haskell = pkgs.mkShellNoCC { packages = haskellLayerTools; };
      };
    };
}
