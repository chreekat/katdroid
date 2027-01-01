# Repairs nixpkgs' from-source Android cross target (`aarch64-android`,
# clang and its runtimes built from LLVM source) where it does not build.
final: prev:
let
  lib = prev.lib;

  # Bionic brings the startup objects; compiler-rt builds none for Android to
  # link to.
  withoutCrtLinks = old: {
    postInstall = lib.concatStringsSep "\n" (
      builtins.filter (line: !lib.hasInfix "clang_rt.crt" line) (lib.splitString "\n" old.postInstall)
    );
  };

  target = prev.stdenv.targetPlatform;
in
lib.optionalAttrs (target.isAndroid && !target.useAndroidPrebuilt) {
  wrapCCWith =
    args:
    let
      wrapped = prev.wrapCCWith args;
    in
    wrapped.overrideAttrs (old: {
      # Clang takes the Android API level from the target; with none it
      # assumes the oldest, and with it emulated thread-local storage. Under
      # a target the tools are not named after, it is told the prefix of
      # their names, so that it finds its linker whatever PATH holds. It
      # looks for this machine's headers too, unless it is told that the
      # system's are elsewhere.
      postFixup = old.postFixup + ''

        sed -i 's/-D__ANDROID_API__=[0-9]*//' $out/nix-support/cc-cflags
        echo " --target=${target.config}${target.androidSdkVersion} -B$out/bin/${wrapped.targetPrefix} --sysroot=/var/empty" >> $out/nix-support/cc-cflags
      '';
    });
}
// lib.optionalAttrs prev.stdenv.hostPlatform.isAndroid {
  bionic = final.callPackage ./bionic.nix {
    clang = final.buildPackages.llvmPackages_21.clangNoLibcNoRt;
    apiLevel = prev.stdenv.hostPlatform.androidSdkVersion;
  };

  android-runtime = final.buildPackages.callPackage ./android-runtime.nix { };

  # Bionic has iconv in its libc since API 28.
  libiconv = final.libcIconv final.bionic;

  llvmPackages_21 = prev.llvmPackages_21.overrideScope (
    llvmFinal: llvm: {
      # The builtins are all a compiler needs of compiler-rt; the rest of
      # it, the sanitizers, does not build against this bionic.
      compiler-rt = llvmFinal.compiler-rt-no-libc;

      compiler-rt-no-libc = llvm.compiler-rt-no-libc.overrideAttrs (
        old:
        withoutCrtLinks old
        // {
          env = (old.env or { }) // {
            # compiler-rt's Android sources include libc headers even in the
            # build that comes before a libc; bionic's need no compiler.
            NIX_CFLAGS_COMPILE = "${old.env.NIX_CFLAGS_COMPILE or ""} -isystem ${final.bionic.dev}/include";
          };
        }
      );

      # Static only, to be linked into what uses it: an APK cannot carry
      # libunwind.so.1, taking only names that end in .so.
      libunwind =
        (llvm.libunwind.override {
          enableShared = false;
          doFakeLibgcc = false;
        }).overrideAttrs
          (old: {
            env = (old.env or { }) // {
              # Clang links every Android program against libunwind.a, which
              # does not exist while libunwind itself is being built.
              NIX_CFLAGS_LINK = "${old.env.NIX_CFLAGS_LINK or ""} --unwindlib=none";
            };
          });
    }
  );
}
