# Rust as its project gives it out, with the standard library for Android:
# nixpkgs' has that only from a whole build of Rust with nixpkgs' own NDK.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zlib,
}:
{
  version,
  # Of the compiler and of the library for Android.
  hash,
  androidHash,
}:
let
  part =
    name: sha256:
    fetchurl {
      url = "https://static.rust-lang.org/dist/${name}.tar.xz";
      inherit sha256;
    };
in
stdenv.mkDerivation {
  pname = "rust-android";
  inherit version;
  srcs = [
    (part "rust-${version}-x86_64-unknown-linux-gnu" hash)
    (part "rust-std-${version}-aarch64-linux-android" androidHash)
  ];
  sourceRoot = ".";
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    stdenv.cc.cc.lib
    zlib
  ];
  installPhase = ''
    patchShebangs */install.sh
    ./rust-${version}-*/install.sh --prefix=$out --disable-ldconfig \
      --components=rustc,cargo,rust-std-x86_64-unknown-linux-gnu
    ./rust-std-${version}-*/install.sh --prefix=$out --disable-ldconfig
  '';
  # Its libraries for the phone are not this machine's to change.
  dontStrip = true;
  autoPatchelfIgnoreMissingDeps = true;
  meta = {
    description = "Rust's compiler, with its standard library for Android";
    homepage = "https://www.rust-lang.org";
    license = [
      lib.licenses.mit
      lib.licenses.asl20
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
}
