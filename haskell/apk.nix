# An APK built with single tools, without Gradle: aapt2, javac, d8, a signer.
{
  lib,
  runCommand,
  writeShellScriptBin,
  fetchurl,
  jdk_headless,
  aapt,
  apksigner,
  bundletool,
  zip,
  unzip,
  python3,
  # What the app is compiled against.
  androidJar,
  name,
  # Holds AndroidManifest.xml and `java`.
  source,
  # The native code the app calls, laid out as ../test/jni does.
  native,
  # The app's directory of resources, `res` in other projects.
  appResources ? null,
  # A directory of files for the app to read as they are, by AssetManager.
  appAssets ? null,
  # Android libraries (.aar) and Java ones (.jar) with all that they need in
  # turn: nothing is looked up. What an Android library's manifest asks for
  # is printed, and is for the app's own to ask for.
  androidLibraries ? [ ],
  # Oldest Android the app installs on.
  minApiLevel,
  # The Android the app is made for.
  targetApiLevel,
  # A whole number, by which Android tells an update from an older version.
  versionCode ? 1,
  # What the user sees as the version.
  versionName ? "1",
  # Further flags for aapt2 link.
  linkFlags ? [ ],
}:
let
  path = directory: if directory == null then "" else "${directory}";
  # d8 is one of R8's entry points.
  r8 = fetchurl {
    url = "https://dl.google.com/android/maven2/com/android/tools/r8/9.6.3/r8-9.6.3.jar";
    hash = "sha256-G2oa4uCIx4ISVsceHl33sNCx5O05e+3neb/hFnVIlaw=";
  };
  # With a key that anyone has.
  sign = "${lib.getExe apksigner} sign --ks ${./test.keystore} --ks-pass pass:katdroid";
  # Signs the app anew, with the options of `apksigner sign`:
  # `--ks KEYSTORE --out APP.apk`. The key stays out of the Nix store, which
  # all on the machine can read.
  withOwnKey = writeShellScriptBin "${name}-sign" ''
    # Else it would sign the one in the store in place.
    case " $* " in
      *" --out "*) ;;
      *)
        echo "say where the signed app goes: --out APP.apk" >&2
        exit 1
        ;;
    esac
    exec ${lib.getExe apksigner} sign "$@" ${app}
  '';
  # What the Play Store takes of a new app, not signed: see bundleWithOwnKey.
  # It has in it what the APK has.
  bundle =
    runCommand "${name}.aab"
      {
        nativeBuildInputs = [
          aapt
          bundletool
          python3
        ];
      }
      ''
        aapt2 convert --output-format proto -o proto.apk ${app}
        python3 -I - <<'PYTHON'
        import re, zipfile
        # A bundle has each kind of file in a directory of its own, and what
        # no rule is for under `root`.
        places = [
            (r"AndroidManifest\.xml", "manifest/"),
            (r"classes\d*\.dex", "dex/"),
            (r"resources\.pb|(res|lib|assets)/.*", ""),
            # The APK's signature.
            (r"META-INF/([^/]*\.(SF|RSA|DSA|EC)|MANIFEST\.MF)", None),
            (r".*", "root/"),
        ]
        apk = zipfile.ZipFile("proto.apk")
        with zipfile.ZipFile("base.zip", "w") as base:
            for name in sorted(apk.namelist()):
                place = next(place for pattern, place in places if re.fullmatch(pattern, name))
                if place is not None:
                    base.writestr(zipfile.ZipInfo(place + name), apk.read(name), zipfile.ZIP_DEFLATED)
        PYTHON
        # For an app whose manifest lets the phone map its libraries from the
        # APK, and not unpack them first: with pages of 16 KB it can do so only
        # if they are aligned to that.
        cat > config.json <<END
        {
          "optimizations": {
            "uncompressNativeLibraries": { "enabled": true, "alignment": "PAGE_ALIGNMENT_16K" }
          }
        }
        END
        bundletool build-bundle --modules=base.zip --config=config.json --output=$out
        bundletool validate --bundle=$out > /dev/null
      '';
  # Signs the bundle for an upload to the Play Store, with the options of
  # `jarsigner`, last the key's name:
  # `-keystore KEYSTORE -signedjar APP.aab NAME`.
  bundleWithOwnKey = writeShellScriptBin "${name}-sign-bundle" ''
    # Else it would sign the one in the store in place.
    case " $* " in
      *" -signedjar "*) ;;
      *)
        echo "say where the signed bundle goes: -signedjar APP.aab" >&2
        exit 1
        ;;
    esac
    exec ${lib.getExe' jdk_headless "jarsigner"} "''${@:1:$#-1}" ${bundle} "''${@: -1}"
  '';
  app = runCommand "${name}.apk"
    {
      nativeBuildInputs = [
        jdk_headless
        aapt
        zip
        unzip
        python3
      ];
      # The first is for one made from this one.
      passthru = {
        inherit
          sign
          withOwnKey
          bundle
          bundleWithOwnKey
          ;
      };
    }
    ''
      # Sorts out what is in the library $1.
      add() {
        local name=$(basename "$1") directory
        if [[ $name == *.jar ]]; then
          ln -s "$1" "jars/$name"
          return
        fi
        directory=libraries/$name
        unzip -q "$1" -d "$directory"
        for jar in $(cd "$directory" && find classes.jar libs -name '*.jar' 2> /dev/null); do
          ln -s "$PWD/$directory/$jar" "jars/$name-$(basename "$jar")"
        done
        if [ -n "$(ls "$directory/res" 2> /dev/null)" ]; then
          aapt2 compile --dir "$directory/res" -o "compiled/libraries/$name.zip"
        fi
        if [ -d "$directory/assets" ]; then cp -r "$directory/assets/." assets; fi
        if [ -d "$directory/jni/arm64-v8a" ]; then cp "$directory"/jni/arm64-v8a/*.so lib/arm64-v8a; fi
        python3 -I - "$directory/AndroidManifest.xml" "$name" > package <<'PYTHON'
      import sys
      import xml.etree.ElementTree as tree
      manifest = tree.parse(sys.argv[1]).getroot()
      print(manifest.get("package"))
      android = "{http://schemas.android.com/apk/res/android}"
      for element in [*manifest, *manifest.iterfind("application/*")]:
          if element.tag not in ("application", "uses-sdk"):
              print(sys.argv[2], "asks for", element.tag, element.get(android + "name"), file=sys.stderr)
          minimum = element.get(android + "minSdkVersion")
          if element.tag == "uses-sdk" and minimum and int(minimum) > ${minApiLevel}:
              sys.exit(f"{sys.argv[2]} needs API level {minimum}, and the app runs from ${minApiLevel} on")
      PYTHON
        packages+=("$(cat package)")
      }

      mkdir -p libraries jars compiled/libraries assets lib/arm64-v8a generated
      packages=()
      ${lib.concatMapStrings (library: "add ${library}\n") androidLibraries}
      if [ -n "${path appResources}" ]; then
        aapt2 compile --dir ${path appResources} -o compiled/app.zip
      fi
      # The app's last, as the last to define a resource has its way.
      overlays=()
      for zip in compiled/libraries/*.zip compiled/app.zip; do
        [ -e "$zip" ] || continue
        overlays+=(-R "$zip")
      done

      # aapt2 would take it, and not the one given here.
      if grep -E 'android:version(Code|Name)' ${source}/AndroidManifest.xml; then
        echo "the version is for versionCode and versionName to say, not for the manifest"
        exit 1
      fi
      aapt2 link -o app.apk --manifest ${source}/AndroidManifest.xml -I ${androidJar} \
        --min-sdk-version ${minApiLevel} --target-sdk-version ${targetApiLevel} \
        --version-code ${toString versionCode} --version-name ${lib.escapeShellArg versionName}${lib.concatMapStrings (flag: " ${flag}") linkFlags} \
        --auto-add-overlay "''${overlays[@]}" --java generated \
        ''${packages:+--extra-packages "$(IFS=:; echo "''${packages[*]}")"}

      mkdir classes
      javac -source 8 -target 8 -Xlint:-options -bootclasspath ${androidJar} -d classes \
        -cp "$(find jars -name '*.jar' | paste -sd :)" \
        $(find -L ${source}/java ${native}/java generated -name '*.java')
      # Else the app is only found to lack it when it is opened.
      activity=$(aapt2 dump badging app.apk | sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p")
      if [ ! -e "classes/''${activity//.//}.class" ]; then
        echo "the manifest starts $activity, which is not in the Java"
        exit 1
      fi
      java -cp ${r8} com.android.tools.r8.D8 --lib ${androidJar} --min-api ${minApiLevel} --output . \
        $(find classes -name '*.class') $(find jars -name '*.jar')

      cp -rL --no-preserve=mode ${native}/{lib,assets} .
      if [ -n "${path appAssets}" ]; then cp -rL --no-preserve=mode ${path appAssets}/. assets; fi
      find classes*.dex lib assets -exec touch -d 1980-01-01T00:00:00Z {} +
      TZ=UTC zip -q -X -r app.apk classes*.dex lib assets

      # What Java libraries look for beside their classes. The rest is for
      # tools, or, with what a library's licenses ask for, for the app to give.
      python3 -I - jars/*.jar <<'PYTHON'
      import sys, zipfile
      files, services = {}, {}
      for path in sys.argv[1:]:
          jar = zipfile.ZipFile(path)
          for name in jar.namelist():
              # The last is what Kotlin's compiler reads.
              if name.endswith(("/", ".class", ".kotlin_metadata")) or "Main/default/" in name:
                  continue
              content = jar.read(name)
              if name.startswith("META-INF/services/"):
                  services.setdefault(name, []).append(content)
              elif name.startswith("META-INF/"):
                  if not name.endswith((".MF", ".version", ".kotlin_module", ".pro", ".json")) and "/maven/" not in name:
                      print(path, "has, not in the app:", name, file=sys.stderr)
              elif files.setdefault(name, content) != content:
                  sys.exit(f"two libraries have a file {name}, and not the same")
      files |= {name: b"\n".join(parts) for name, parts in services.items()}
      with zipfile.ZipFile("app.apk", "a") as apk:
          for name, content in sorted(files.items()):
              apk.writestr(zipfile.ZipInfo(name), content, zipfile.ZIP_DEFLATED)
      PYTHON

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
    '';
in
app
