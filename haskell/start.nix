# For the phone that adb reaches: `install` puts the APK $1 on it, and `start`
# starts the app of that APK afresh. $2, if given, is the name that a
# development build is to be reached by.
{ lib, buildPackages }:
let
  adb = lib.getExe' buildPackages.android-tools "adb";
in
{
  install = buildPackages.writeShellScript "install-app" ''
    timeout 120 ${adb} install -r -g "$1" || {
      echo "not installed, or not within two minutes: does the phone show a question?" >&2
      exit 1
    }
  '';

  start = buildPackages.writeShellScript "start-app" ''
    set -euo pipefail
    adb=${adb}
    component=$(${lib.getExe' buildPackages.aapt "aapt2"} dump badging "$1" \
      | sed -n "s/^package: name='\([^']*\)'.*/\1/p; s/^launchable-activity: name='\([^']*\)'.*/\1/p" \
      | paste -sd /)
    $adb shell am start -S -W -n "$component" ''${2:+--es readydroid "$2"} > /dev/null
    # One that crashed at once has no process.
    $adb shell pidof "''${component%/*}" > /dev/null || {
      $adb logcat -d -b crash | tail -30 >&2
      exit 1
    }
  '';
}
