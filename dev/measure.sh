# Times the ways of getting a change onto the phone that adb reaches, with the
# files named by the environment. Prints times and no positions. Takes the
# development app off the phone when it ends.
set -uo pipefail

work=$(mktemp -d)
package=katdroid.dev
now() { date +%s%N; }
since() { echo "$(( ($(now) - $1) / 1000000 )) ms"; }

cleanup() {
    [ -n "${watcher-}" ] && { pkill -P "$watcher"; kill "$watcher"; }
    kill "${log-}"
    adb uninstall "$package" > /dev/null
    adb forward --remove tcp:7010; adb forward --remove tcp:7011; adb forward --remove tcp:7012
    rm -rf "$work"
} 2> /dev/null
trap cleanup EXIT

# Waits up to $2 seconds for $1 in the app's log.
seen() {
    local end=$((SECONDS + $2))
    until grep -qF "$1" "$work/log"; do
        if [ $SECONDS -ge $end ]; then
            echo "not in the log after $2 s: $1"
            tail -25 "$work/ghcid"
            adb logcat -d -b crash | tail -40
            return 1
        fi
        sleep 0.005
    done
}

open_app() {
    adb shell am force-stop "$package"
    adb shell am start -W -n "$package/.MainActivity" | grep -E 'TotalTime|Error'
    for _ in $(seq 50); do
        adb shell cat /proc/net/tcp | grep ' 0100007F:1B62 .* 0A ' > /dev/null && return
        sleep 0.1
    done
    echo "the app does not listen on the phone's own address"
    return 1
}

# Starts ghcid on the sources in $1 with the flags after $2, a line it logs.
connect() {
    local started line=$2 sources=$1
    shift 2
    : > "$work/log"
    started=$(now)
    (cd "$sources" && exec script -qfc "$ghcid $(printf '%q ' "$@") Reload.hs" /dev/null) \
        < /dev/null > "$work/ghcid" 2>&1 &
    watcher=$!
    seen "$line" 300 && echo "until the code first runs: $(since "$started")"
}

disconnect() { pkill -P "$watcher"; kill "$watcher"; watcher=; sleep 1; } 2> /dev/null

# Sets the number that $2 names in file $1, eight times over, and times the
# log saying so.
edits() {
    local started value
    for value in 31 32 33 34 35 36 37 38; do
        sleep 1.5
        sed "s/^$2 = .*/$2 = $value/" "$1" > "$work/edited"
        started=$(now)
        cp "$work/edited" "$1.new" && mv "$1.new" "$1"
        seen "$3 $value runs" 60 || return
        echo "$3 edited, until it runs: $(since "$started")"
    done
}

echo "== phone: $(adb shell getprop ro.product.model), API $(adb shell getprop ro.build.version.sdk), page $(adb shell getconf PAGE_SIZE)"
adb logcat -T 1 -s katdroid:I > "$work/log" & log=$!

echo "== a finished APK, 10 MB, installed over itself and started"
for _ in 1 2 3; do
    : > "$work/log"
    started=$(now)
    adb install -r -g "$gps" > /dev/null || exit 1
    echo "install: $(since "$started")"
    adb shell am start -S -W -n katdroid.gps/.MainActivity > /dev/null
    seen "kept from before" 20 && echo "install and start, until its code runs: $(since "$started")"
done
adb shell am force-stop katdroid.gps

echo "== the development app"
adb install -r -g "$app" || exit 1
for port in 7010 7011 7012; do adb forward tcp:$port tcp:$port > /dev/null; done
cp -r --no-preserve=mode "$sources" "$work/src"
open_app || exit 1
echo "-- first time, sending all packages"
connect "$work/src" "version 24 runs" || exit 1
edits "$work/src/App.hs" version version || exit 1
adb shell uiautomator dump /data/local/tmp/ui.xml > /dev/null
adb shell cat /data/local/tmp/ui.xml | grep -o 'version [0-9]*' | sed 's/^/on the screen: /'
adb shell rm /data/local/tmp/ui.xml
echo "memory of the app:$(adb shell dumpsys meminfo $package | grep -m1 'TOTAL PSS')"
disconnect
echo "-- ghcid started again, the app left running"
connect "$work/src" "version 38 runs"
disconnect
echo "-- the app started again too"
open_app && connect "$work/src" "version 38 runs"
disconnect

echo "== 27,000 lines under the app"
cp -r --no-preserve=mode "$large" "$work/large"
open_app || exit 1
connect "$work/large" "leaf 24 runs" -XHaskell2010 -XImportQualifiedPost -w || exit 1
edits "$work/large/Distribution/PackageDescription/Parsec.hs" versionP leaf
edits "$work/large/Distribution/Types/Version.hs" versionV center
echo "done"
