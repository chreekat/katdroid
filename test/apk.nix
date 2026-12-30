# An APK built with single tools, without Gradle: aapt2, javac, d8, a signer.
{
  lib,
  runCommand,
  fetchurl,
  jdk_headless,
  aapt,
  apksigner,
  zip,
  python3,
  # What the app is compiled against.
  androidJar,
  name,
  # Holds AndroidManifest.xml and `java`.
  source,
  # The Haskell library the app calls, laid out as ./jni does.
  native,
  # Oldest Android the app installs on.
  minApiLevel,
  # The Android the app is made for.
  targetApiLevel,
  # Further flags for aapt2 link.
  linkFlags ? [ ],
}:
let
  # d8 is one of R8's entry points.
  r8 = fetchurl {
    url = "https://dl.google.com/android/maven2/com/android/tools/r8/9.6.3/r8-9.6.3.jar";
    hash = "sha256-G2oa4uCIx4ISVsceHl33sNCx5O05e+3neb/hFnVIlaw=";
  };
  sign = "${lib.getExe apksigner} sign --ks ${./test.keystore} --ks-pass pass:katdroid";
in
runCommand "${name}.apk"
  {
    nativeBuildInputs = [
      jdk_headless
      aapt
      zip
      python3
    ];
    # For one made from this one.
    passthru = { inherit sign; };
  }
  ''
    aapt2 link -o app.apk --manifest ${source}/AndroidManifest.xml -I ${androidJar} \
      --min-sdk-version ${minApiLevel} --target-sdk-version ${targetApiLevel} \
      --version-code 1 --version-name 1${lib.concatMapStrings (flag: " ${flag}") linkFlags}

    mkdir classes
    javac -source 8 -target 8 -Xlint:-options -bootclasspath ${androidJar} -d classes \
      $(find -L ${source}/java ${native}/java -name '*.java')
    # Else the app is only found to lack it when it is opened.
    activity=$(aapt2 dump badging app.apk | sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p")
    if [ ! -e "classes/''${activity//.//}.class" ]; then
      echo "the manifest starts $activity, which is not in the Java"
      exit 1
    fi
    java -cp ${r8} com.android.tools.r8.D8 --lib ${androidJar} --min-api ${minApiLevel} --output . \
      $(find classes -name '*.class')

    cp -rL --no-preserve=mode ${native}/{lib,assets} .
    find classes.dex lib assets -exec touch -d 1980-01-01T00:00:00Z {} +
    TZ=UTC zip -q -X -r app.apk classes.dex lib assets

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

    ${sign} --out $out app.apk
  ''
