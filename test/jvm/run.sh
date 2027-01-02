# Runs the Haskell layer's Haskell, C and Java on this machine, with GHC and a
# Java VM of its own and stand-ins for what it takes of Android's classes.
# What it makes stays in the directory $2, for the next run to go on from.
# $1 is the root of this repository. bash test/jvm/run.sh ROOT DIRECTORY
set -euo pipefail
root=$(realpath "$1")
app=$root/haskell/app
mkdir -p "$2"
cd "$2"

mkdir -p include build
ln -sf "$app/jni.h" include/readydroid.h
# GHC puts what it makes of a C file beside it, unless it is here.
ln -sf "$app"/{release/Release.hs,release/release.c,compiled/Run.hs,jni.c} .
java=$(dirname "$(dirname "$(realpath "$(command -v javac)")")")

# As haskell-library.nix has it, but for this machine, whose GHC has its
# packages for a shared library as shared libraries.
ghc -v1 -shared -dynamic -fPIC -flink-rts -threaded -no-hs-main -O0 \
    -outputdir build -i"$app/haskell:$root/test/jvm/haskell" \
    -optc-Iinclude -optc-I"$java/include" -optc-I"$java/include/linux" \
    -o libapp.so Release.hs release.c Run.hs jni.c

rm -rf classes
javac -Xlint:all,-serial -Werror -d classes $(find "$app/java" "$root/test/jvm/android" "$root/test/jvm/java" -name '*.java')
java -Xcheck:jni -Djava.library.path=. --enable-native-access=ALL-UNNAMED -cp classes readydroid.jvm.Main > output
diff "$root/test/jvm/expected" output
