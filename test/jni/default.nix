# What an app carries to call the Haskell library: `java`, the class with the
# call, `lib`, the libraries as an APK has them, and `assets`, the licenses
# of what they contain.
{
  runCommand,
  callPackage,
  # The compiler for the phone.
  cc,
  # The Haskell library, with the libraries it needs.
  haskellLibrary,
}:
runCommand "readydroid-answer-jni" { } ''
  mkdir -p $out/lib/arm64-v8a $out/assets
  cp -r ${haskellLibrary}/licenses $out/assets/licenses
  cp -r ${./java} $out/java
  cp ${haskellLibrary}/lib/*.so $out/lib/arm64-v8a/
  ${cc}/bin/${cc.targetPrefix}cc -shared -O2 -I${callPackage ../../base/jni.nix { }} \
    -Wl,-soname,libanswer-jni.so -o $out/lib/arm64-v8a/libanswer-jni.so \
    ${./answer.c} -L$out/lib/arm64-v8a -lanswer
''
