# ghcid has an edit run in a development build, in an emulator with Android's
# real libc: all of the loop but Java. The app is another than the one that
# the build is of, as no build has its app's Haskell.
{
  lib,
  stdenv,
  buildPackages,
  android-runtime,
  # What haskell/app/default.nix makes.
  app,
}:
let
  tool = tool: "${stdenv.cc.bintools}/bin/${stdenv.cc.targetPrefix}${tool}";
in
buildPackages.runCommand "feedback-loop"
  {
    nativeBuildInputs = [
      buildPackages.aapt
      (buildPackages.callPackage ../../haskell/app/development/ghcid-fork.nix { })
      buildPackages.procps
      buildPackages.socat
      buildPackages.util-linux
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
    # The names that the app listens under.
    listening() {
      sed -n "s/.* 00010000 .*@readydroid-check-\\(.*\\)/\\1/p" /proc/net/unix | sort | paste -sd ' '
    }
    start() {
      ${stdenv.hostPlatform.emulator buildPackages} \
        -E LD_LIBRARY_PATH=${android-runtime}:${app.haskellLibraries.development}/lib \
        ./process check packages > process.log 2>&1 &
      process=$!
      for _ in $(seq 100); do [ "$(listening)" = "ghci stderr stdout" ] && break; sleep 0.1; done
      [ "$(listening)" = "ghci stderr stdout" ] || fail "listens as: $(listening)"
      # No port: another app could connect to one, or another machine.
      if cat /proc/net/tcp /proc/net/tcp6 2> /dev/null | grep ' 0A '; then fail "listens on a port"; fi
      # In place of adb.
      forwards=()
      for name in 7010:ghci 7011:stdout 7012:stderr; do
        socat TCP-LISTEN:''${name%:*},bind=127.0.0.1,reuseaddr \
          ABSTRACT-CONNECT:readydroid-check-''${name#*:} &
        forwards+=($!)
      done
      echo $process ''${forwards[@]} > started
      for _ in $(seq 100); do [ $(grep -c ' 0A ' /proc/net/tcp) = 3 ] && return; sleep 0.1; done
      fail "socat does not listen"
    }
    stop() {
      [ -e started ] || return 0
      kill $(cat started) 2> /dev/null || true
      for _ in $(seq 100); do cat /proc/net/tcp | grep -q ' 0A ' || return 0; sleep 0.1; done
    }
    # As the app's own ghcid has it: a new app for each GHCi.
    session() {
      cd ..
      stop
      start
      cd modules
      exec ${lib.getExe app.ghci}
    }
    export -f fail listening start stop session
    # Of the session that this check started last.
    ghci_runs() { pgrep -s $session -f -- --interactive > /dev/null; }

    cp --no-preserve=mode ${./App.hs} modules/App.hs
    cd modules
    # Runs on for a while after the app has the new code.
    setsid ghcid -c 'bash -c session' \
      --test 'Reload.reload >> Control.Concurrent.threadDelay 2000000' > ../ghcid.log 2>&1 &
    session=$!
    cd ..
    await "version 1: 3.75" answers
    [ -z "$(listening)" ] || fail "still listens as: $(listening)"
    # While that code runs, so that ghcid interrupts it.
    sed -i 's/"version 1/"version 2/' modules/App.hs
    await "version 2: 3.75" answers
    # Nor is that the end if GHC dies: the next save starts it anew.
    pkill -KILL -s $session -f -- --interactive
    for _ in $(seq 100); do ghci_runs || break; sleep 0.1; done
    sleep 2
    sed -i 's/"version 2/"version 3/' modules/App.hs
    await "version 3: 3.75" answers

    # GHCi is not left behind.
    kill -KILL $session
    for _ in $(seq 100); do ghci_runs || break; sleep 0.1; done
    if ghci_runs; then fail "GHCi outlives ghcid"; fi
    stop

    # Nor does it take all the memory there is, though it has more to do.
    start
    cd modules
    READYDROID_GHCI_MEMORY=100 setsid ${lib.getExe app.ghci} < <(sleep 60) > ../ghcid.log 2>&1 &
    session=$!
    cd ..
    for _ in $(seq 300); do grep 'more than 100 MB of memory' ghcid.log && break; sleep 0.1; done
    for _ in $(seq 20); do ghci_runs || break; sleep 0.1; done
    if ghci_runs; then fail "GHC goes on past its limit"; fi
    grep 'more than 100 MB of memory' ghcid.log > /dev/null || fail "does not say that memory ran out"
    stop

    # A release has neither the interpreter nor what lets a debugger in; the
    # same looks find both in the development build.
    interprets() { ${tool "strings"} $1/lib/libapp.so | grep 'GHCi\.Message' > /dev/null; }
    debuggable() { aapt2 dump badging $1 > badging; grep -q application-debuggable badging; }
    interprets ${app.haskellLibraries.development} || fail "no interpreter for development"
    debuggable ${app.development} || fail "development build not debuggable"
    if interprets ${app.haskellLibraries.release}; then fail "an interpreter in the release"; fi
    if debuggable ${app.release}; then fail "the release is debuggable"; fi
    touch $out
  ''
