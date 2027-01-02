# What Gradle does with an SDK directory, step by step and in seconds: the
# Java and the .aidl files of ../aidl-app become classes, and its manifest an
# APK of no code.
{
  runCommand,
  jdk21_headless,
  unzip,
  # What ANDROID_HOME points at.
  androidSdk,
  # The platform in it to compile against, and its API level.
  platform,
  apiLevel,
}:
runCommand "sdk-${platform}"
  {
    nativeBuildInputs = [
      jdk21_headless
      unzip
    ];
    app = ../aidl-app/src/main;
    platform = "${androidSdk}/platforms/android-${platform}";
  }
  ''
    # As Gradle adds it.
    sed 's/<manifest /&package="readydroid.aidl" /' $app/AndroidManifest.xml > AndroidManifest.xml
    mkdir java
    for tools in ${androidSdk}/build-tools/*; do
      $tools/aidl --lang=java -p $platform/framework.aidl -I $app/aidl -o java $(find $app/aidl -name '*.aidl')
      $tools/aapt2 link -I $platform/android.jar --manifest AndroidManifest.xml -o app.apk \
        --min-sdk-version 30 --target-sdk-version ${apiLevel}
      $tools/aapt2 dump badging app.apk > badging
      grep "package: name='readydroid.aidl'.* compileSdkVersion='${apiLevel}'" badging
    done
    find java $app/java -name '*.java' > files

    # As for Java 8.
    mkdir old new
    javac -Xlint:-options -source 8 -target 8 -bootclasspath $platform/android.jar \
      -cp ${androidSdk}/build-tools/36.0.0/core-lambda-stubs.jar -d old @files

    # As for later ones: javac takes Java's own classes from a module, which
    # Gradle makes of this jar as follows. The rest are in android.jar.
    {
      echo 'module java.base {'
      unzip -Z1 $platform/core-for-system-modules.jar '*.class' | sed 's#/[^/]*$##; s#/#.#g; s/.*/exports &;/' | sort -u
      echo '}'
    } > module-info.java
    javac --system=none --patch-module java.base=$platform/core-for-system-modules.jar -d module module-info.java
    (cd module && unzip -q $platform/core-for-system-modules.jar '*.class')
    version=$(javac --version | sed 's/javac //')
    jmod create --module-version "$version" --target-platform linux-amd64 --class-path module java.base.jmod
    jlink --module-path java.base.jmod --add-modules java.base --output system --disable-plugin system-modules
    cp ${jdk21_headless}/lib/openjdk/lib/jrt-fs.jar system/lib
    javac -Werror --system system -source 17 -target 17 -cp $platform/android.jar -d new @files

    for classes in old new; do
      for class in MainActivity AnswerService 'IAnswer$Stub$Proxy'; do
        [ -e "$classes/readydroid/aidl/$class.class" ]
      done
    done
    touch $out
  ''
