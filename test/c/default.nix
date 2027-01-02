# The same answer from C alone, laid out as ../jni is.
{
  runCommand,
  callPackage,
  # The compiler for the phone.
  cc,
}:
runCommand "readydroid-answer-c" { } ''
  mkdir -p $out/lib/arm64-v8a $out/assets
  cp -r ${../jni/java} $out/java
  ${cc}/bin/${cc.targetPrefix}cc -shared -O2 -I${callPackage ../../base/jni.nix { }} \
    -Wl,-soname,libanswer-jni.so -o $out/lib/arm64-v8a/libanswer-jni.so ${./answer.c}
''
