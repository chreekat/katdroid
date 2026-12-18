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
in
lib.optionalAttrs prev.stdenv.hostPlatform.isAndroid {
  llvmPackages_21 = prev.llvmPackages_21.overrideScope (
    _: llvm: {
      compiler-rt-libc = llvm.compiler-rt-libc.overrideAttrs withoutCrtLinks;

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
