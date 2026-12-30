# ghcid has an edit run in a development build, in an emulator with Android's
# real libc: all of the loop but Java. The app is another than the one that
# the build is of, as no build has its app's Haskell.
{
  lib,
  stdenv,
  buildPackages,
  android-runtime,
  # What app/default.nix makes.
  app,
}:
let
  tool = tool: "${stdenv.cc.bintools}/bin/${stdenv.cc.targetPrefix}${tool}";
in
buildPackages.runCommand "feedback-loop"
  {
    nativeBuildInputs = [
      buildPackages.aapt
      buildPackages.haskellPackages.ghcid
      buildPackages.procps
    ];
  }
  ''
    fail() {
      echo "$1"
      tail -n 40 ghcid.log process.log || true
      exit 1
    }
    # Waits up to a minute for the line $1 at the end of the file $2.
    await() {
      for _ in $(seq 600); do
        tail -n 1 $2 2> /dev/null | grep -qx "$1" && return
        sleep 0.1
      done
      fail "$2 does not end in: $1"
    }

    ${stdenv.cc}/bin/${stdenv.cc.targetPrefix}clang ${./process.c} -o process -ldl \
      -Wl,--dynamic-linker=${android-runtime}/linker64 -Wl,-rpath,${android-runtime}
    mkdir packages modules
    start() {
      ${stdenv.hostPlatform.emulator buildPackages} \
        -E LD_LIBRARY_PATH=${android-runtime}:${app.libraries.development}/lib \
        ./process packages > process.log 2>&1 &
      process=$!
      for _ in $(seq 100); do [ $(listening | wc -l) -ge 3 ] && return; sleep 0.1; done
      fail "listens on: $(listening | paste -sd ' ')"
    }

    # Its two ports for output and the one for GHCi, and no address but the
    # loopback one.
    listening() {
      cat /proc/net/tcp /proc/net/tcp6 2> /dev/null | sed -n 's/^ *[0-9]*: \([^ ]*\) [^ ]* 0A .*/\1/p'
    }
    start
    [ "$(listening | sort | paste -sd ' ')" = "0100007F:1B62 0100007F:1B63 0100007F:1B64" ] \
      || fail "listens on: $(listening | paste -sd ' ')"

    cp --no-preserve=mode ${./App.hs} modules/App.hs
    cd modules
    ghcid -c ${lib.getExe app.ghci} --test Reload.reload > ../ghcid.log 2>&1 &
    cd ..
    await "version 1: 3.75" answers
    sed -i 's/"version 1/"version 2/' modules/App.hs
    await "version 2: 3.75" answers

    # What ghcid does when a file is saved while code runs.
    kill -INT -- "-$(ps -o pgid= -p $(pgrep -f -- --interactive | head -n 1) | tr -d ' ')"
    sed -i 's/"version 2/"version 3/' modules/App.hs
    await "version 3: 3.75" answers

    # GHCi is not left behind, and the app does not keep another one waiting.
    pkill -KILL -x ghcid
    for _ in $(seq 100); do pgrep -f -- --interactive > /dev/null || break; sleep 0.1; done
    if pgrep -f -- --interactive; then fail "GHCi outlives ghcid"; fi
    for _ in $(seq 100); do [ -z "$(listening)" ] && break; sleep 0.1; done
    [ -z "$(listening)" ] || fail "still listens on: $(listening | paste -sd ' ')"
    kill $process

    # Nor does it take all the memory there is.
    start
    cd modules
    KATDROID_GHCI_MEMORY=100 timeout 60 ${lib.getExe app.ghci} < /dev/null > ../ghcid.log 2>&1 || true
    cd ..
    grep 'more than 100 MB of memory' ghcid.log || fail "does not say that memory ran out"

    # A release has neither the interpreter nor what lets a debugger in; the
    # same looks find both in the development build.
    interprets() { ${tool "strings"} $1/lib/libapp.so | grep 'GHCi\.Message' > /dev/null; }
    debuggable() { aapt2 dump badging $1 > badging; grep -q application-debuggable badging; }
    interprets ${app.libraries.development} || fail "no interpreter for development"
    debuggable ${app.development} || fail "development build not debuggable"
    if interprets ${app.libraries.release}; then fail "an interpreter in the release"; fi
    if debuggable ${app.release}; then fail "the release is debuggable"; fi
    touch $out
  ''
