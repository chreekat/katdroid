# Android's API as classes whose methods only throw, one for each public
# class of the platform, made from AOSP's own description of the API.
{
  lib,
  runCommand,
  python3,
  jdk_headless,
  metalava,
  sources,
  # The repositories, or directories of them, whose part of the API to take.
  # Nothing else can be in what that part mentions.
  repositories ? [ "." ],
  # Java files of further classes.
  extraClasses ? [ ],
}:
runCommand "android-stubs"
  {
    nativeBuildInputs = [
      python3
      jdk_headless
      metalava
    ];
  }
  # The options are those that Soong runs metalava with to the same end, in
  # metalavaStubCmd of build/soong/java/java.go. Without a bootclasspath
  # there is no java.lang but the one in the stubs.
  ''
    mkdir api annotations $out
    cat ${lib.concatMapStringsSep " " (file: "${file}") sources.overrides} > overrides
    python3 -I ${./released-api.py} ${sources.flags} overrides api \
      $(cd ${sources.apiText} && find ${toString repositories} -name current.txt -printf "$PWD/%p\n" | LC_ALL=C sort)
    metalava --quiet --source-files api/* --stubs stubs \
      --include-annotations \
      --force-convert-to-warning-nullability-annotations '+*:-android.*:+android.icu.*:-dalvik.*' \
      --hide UnresolvedImport --hide InvalidNullabilityOverride --hide ChangedDefault

    for name in android/annotation/{NonNull,Nullable} androidx/annotation/Recently{NonNull,Nullable}; do
      install -D -m 644 ${sources.annotations}/$name.java annotations/$name.java
    done
    compile() {
      javac -proc:none -nowarn -Xlint:-options -source 8 -target 8 -d $out "$@"
    }
    find stubs annotations -name '*.java' > files
    compile -bootclasspath "" @files ${lib.escapeShellArgs extraClasses}
    # Not for apps to use: AndroidX has annotations for them.
    find annotations -name '*.java' -exec sed -i 's/^public @interface/@interface/' {} +
    compile -bootclasspath $out $(find annotations -name '*.java')
  ''
