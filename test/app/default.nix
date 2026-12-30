# An APK built with single tools, without Gradle: aapt2, javac, d8, a signer.
{
  lib,
  runCommand,
  fetchurl,
  fetchzip,
  jdk_headless,
  aapt,
  apksigner,
  zip,
  python3,
  # What the app is compiled against.
  androidJar,
  # The compiler for the phone.
  cc,
  # The Haskell library the app calls, with the libraries it needs.
  haskellLibrary,
  # Oldest Android the app installs on.
  minApiLevel,
  # The Android the app is made for.
  targetApiLevel,
}:
let
  # d8 is one of R8's entry points.
  r8 = fetchurl {
    url = "https://dl.google.com/android/maven2/com/android/tools/r8/9.6.3/r8-9.6.3.jar";
    hash = "sha256-G2oa4uCIx4ISVsceHl33sNCx5O05e+3neb/hFnVIlaw=";
  };
  # Holds jni.h, which the NDK has in its sysroot.
  libnativehelper = fetchzip {
    url = "https://android.googlesource.com/platform/libnativehelper/+archive/refs/tags/android-16.0.0_r4.tar.gz";
    hash = "sha256-QIkkTPpaj86Q18omQFZBWKvnMP8hNgxH3jmcX0yks9g=";
    stripRoot = false;
  };
in
runCommand "katdroid-answer.apk"
  {
    nativeBuildInputs = [
      jdk_headless
      aapt
      apksigner
      zip
      python3
    ];
  }
  ''
    aapt2 link -o app.apk --manifest ${./AndroidManifest.xml} -I ${androidJar} \
      --min-sdk-version ${minApiLevel} --target-sdk-version ${targetApiLevel} \
      --version-code 1 --version-name 1

    mkdir classes
    javac -source 8 -target 8 -Xlint:-options -bootclasspath ${androidJar} -d classes \
      $(find ${./java} -name '*.java')
    java -cp ${r8} com.android.tools.r8.D8 --lib ${androidJar} --min-api ${minApiLevel} --output . \
      $(find classes -name '*.class')

    mkdir -p lib/arm64-v8a
    cp ${haskellLibrary}/lib/*.so lib/arm64-v8a/
    ${cc}/bin/${cc.targetPrefix}cc -shared -O2 -I${libnativehelper}/include_jni \
      -Wl,-soname,libanswer-jni.so -o lib/arm64-v8a/libanswer-jni.so \
      ${./jni/answer.c} -Llib/arm64-v8a -lanswer
    chmod -R u+w lib

    find classes.dex lib -exec touch -d 1980-01-01T00:00:00Z {} +
    TZ=UTC zip -q -X -r app.apk classes.dex lib

    # Android refuses an app made for API 30 or later whose resource table
    # is compressed or not at a multiple of four bytes.
    python3 -I - <<'PYTHON'
    import struct, zipfile
    info = zipfile.ZipFile("app.apk").getinfo("resources.arsc")
    assert info.compress_type == zipfile.ZIP_STORED
    with open("app.apk", "rb") as apk:
        apk.seek(info.header_offset + 26)
        name, extra = struct.unpack("<HH", apk.read(4))
    assert (info.header_offset + 30 + name + extra) % 4 == 0
    PYTHON

    apksigner sign --ks ${./test.keystore} --ks-pass pass:katdroid --out $out app.apk
  ''
