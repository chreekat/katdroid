# Puts an APK on the phone that adb reaches and starts it afresh. Prints the
# process's id.
{ lib, buildPackages }:
buildPackages.writeShellScript "start-app" ''
  set -euo pipefail
  adb=${lib.getExe' buildPackages.android-tools "adb"}
  component=$(${lib.getExe' buildPackages.aapt "aapt2"} dump badging "$1" \
    | sed -n "s/^package: name='\([^']*\)'.*/\1/p; s/^launchable-activity: name='\([^']*\)'.*/\1/p" \
    | paste -sd /)
  $adb install -r -g "$1" >&2
  $adb shell am start -S -W -n "$component" > /dev/null
  # One that crashed at once has none.
  $adb shell pidof "''${component%/*}" || { $adb logcat -d -b crash | tail -30 >&2; exit 1; }
''
