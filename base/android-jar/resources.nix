# The platform's resources as an APK: what `@android:` in an app's resources
# refers to, by the ids that the phone's own have.
{
  runCommand,
  aapt,
  unzip,
  sources,
  apiLevel,
  versionName,
}:
runCommand "android-resources.apk"
  {
    nativeBuildInputs = [
      aapt
      unzip
    ];
  }
  # As `framework-res` in core/res/Android.bp, with the options that Soong
  # adds in aapt2Flags of build/soong/java/aar.go.
  ''
    cp -r ${sources.resources} source
    chmod -R u+w source
    cd source

    # Colors that apps' widgets are drawn in, a resource table of its own
    # that is a file in this one.
    mkdir colors remote
    aapt2 compile remote_color_resources_res/values/{public,colors}.xml -o colors
    aapt2 link --manifest RemoteThemeColorsAndroidManifest.xml -o colors.apk colors/*.flat
    mkdir -p remote_res/raw remote_res/values
    unzip -p colors.apk resources.arsc > remote_res/raw/remote_views_color_resources.arsc
    cp remote_color_resources_res/symbols.xml remote_res/values

    # Some resources are there only if a feature is, or is not.
    grep -rhoE 'featureFlag= *"[^"]+"' AndroidManifest.xml res \
      | sed -E 's/.*"!?([^"]+)"/\1/' | sort -u \
      | while read -r flag; do
          if grep -qxF "$flag" ${sources.flags}; then on=true; else on=false; fi
          echo "$flag:ro=$on"
        done > flags

    mkdir compiled
    find res -type f -print0 \
      | xargs -0 -n 200 -P $NIX_BUILD_CORES aapt2 compile --pseudo-localize --feature-flags @flags -o compiled
    aapt2 compile --pseudo-localize remote_res/raw/* remote_res/values/* -o remote

    find compiled -name '*.flat' | LC_ALL=C sort > resources
    aapt2 link --manifest AndroidManifest.xml -A assets \
      --private-symbols com.android.internal \
      --no-auto-version --auto-add-overlay --feature-flags @flags \
      --enable-sparse-encoding --enable-compact-entries \
      --min-sdk-version ${apiLevel} --target-sdk-version ${apiLevel} \
      --version-code ${apiLevel} --version-name ${versionName} \
      $(printf -- '-R %s ' remote/*.flat) -o $out @resources
  ''
