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
      versioned = "${target.config}${target.androidSdkVersion}";
    in
    wrapped.overrideAttrs (old: {
      # Clang takes the Android API level from the target; with none it
      # assumes the oldest, and with it emulated thread-local storage. It
      # looks for its linker under the target's name, so the tools are
      # there under that name too.
      postFixup = old.postFixup + ''

        sed -i 's/-D__ANDROID_API__=[0-9]*//' $out/nix-support/cc-cflags
        echo " --target=${versioned}" >> $out/nix-support/cc-cflags
        for tool in $out/bin/${wrapped.targetPrefix}*; do
          ln -s "$(basename "$tool")" "$out/bin/${versioned}-''${tool#$out/bin/${wrapped.targetPrefix}}"
        done
      '';
    });
}
// lib.optionalAttrs prev.stdenv.hostPlatform.isAndroid {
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

      libunwind = llvm.libunwind.overrideAttrs (old: {
        env = (old.env or { }) // {
          # Clang links every Android program against libunwind.a, which
          # does not exist while libunwind itself is being built.
          NIX_CFLAGS_LINK = "${old.env.NIX_CFLAGS_LINK or ""} --unwindlib=none";
        };
      });
    }
  );
}
