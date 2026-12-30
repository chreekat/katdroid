# The library of the development app: the interpreter that GHCi on the
# workstation talks to, and what the code it sends needs of C. Laid out as
# ../test/jni does.
{
  buildPackages,
  callPackage,
}:
let
  # The host has its own JNI_OnLoad.
  jni = buildPackages.runCommand "jni.c" { } ''
    sed '/^JNIEXPORT jint JNI_OnLoad/,/^}/d' ${../test/gps/jni.c} > $out
  '';
  sources = buildPackages.runCommand "dev-sources" { } ''
    mkdir $out
    cp ${./host/Host.hs} $out/Host.hs
    cp ${./app/Handler.hs} $out/Handler.hs
    cp ${./host/host.c} $out/hostc.c
    cp ${jni} $out/jni.c
  '';
  library = callPackage ../haskell-library.nix {
    name = "dev";
    sources = map (name: "${sources}/${name}") [
      "Host.hs"
      "Handler.hs"
      "hostc.c"
      "jni.c"
    ];
    packages = packages: [ packages.iserv-proxy ];
    exports = [ "JNI_OnLoad" ];
    flags = [
      # See the functions named __wrap in host.c.
      "-optl-Wl,--wrap=loadNativeObj"
      "-optl-Wl,--wrap=mmapForLinker"
      "-optl-Wl,--wrap=mmapAnonForLinker"
      "-optl-Wl,--wrap=munmapForLinker"
    ];
  };
in
buildPackages.runCommand "katdroid-dev-native" { } ''
  mkdir -p $out/lib $out/assets $out/java
  ln -s ${library}/lib $out/lib/arm64-v8a
  ln -s ${library}/licenses $out/assets/licenses
''
